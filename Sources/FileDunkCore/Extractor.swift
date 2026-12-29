import Compression
import Foundation

/// 에이전트가 바로 읽지 못하는 문서에서 글자만 뽑는다.
public enum Extractor {
    static let sizeLimit = 200 * 1024 * 1024

    static func text(of file: URL) async throws -> String {
        let text: String
        switch file.pathExtension.lowercased() {
        case "xlsx": text = try await withArchive(file) { try await xlsx($0) }
        case "pptx": text = try await withArchive(file) { try await pptx($0) }
        case "hwpx": text = try await withArchive(file) { try await hwpx($0) }
        case "hwp": text = try HWP.text(Data(contentsOf: file))
        default: text = try await textutil(file)
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FileDunkError(L("\(file.lastPathComponent)에 읽을 글자가 없습니다"))
        }
        return text
    }

    private static func textutil(_ file: URL) async throws -> String {
        let out = await ProcessRunner.capture(executable: URL(fileURLWithPath: "/usr/bin/textutil"),
                                              arguments: ["-convert", "txt", "-stdout", file.path], timeout: 30)
        guard let out, out.exitCode == 0 else { throw FileDunkError(L("\(file.lastPathComponent)에서 글자를 꺼내지 못했습니다")) }
        return out.stdout
    }

    // MARK: 압축 안의 XML

    struct Archive {
        let url: URL
        let names: Set<String>

        func xml(_ name: String) async throws -> Data? {
            guard names.contains(name) else { return nil }
            let pattern = name.map { "[]*?\\".contains($0) ? "\\\($0)" : String($0) }.joined()
            let out = await ProcessRunner.capture(executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                                                  arguments: ["-p", url.path, pattern], timeout: 60)
            guard let out, out.exitCode == 0 else { throw FileDunkError(L("문서 안의 내용을 읽지 못했습니다")) }
            return Data(out.stdout.utf8)
        }

        /// 관계 파일에서 ID와 실제 경로를 읽는다.
        func relations(of part: String) async throws -> [(id: String, type: String, path: String)] {
            let folder = (part as NSString).deletingLastPathComponent
            let name = (part as NSString).lastPathComponent
            guard let data = try await xml("\(folder)/_rels/\(name).rels") else { return [] }
            var list: [(String, String, String)] = []
            try XML.read(data, start: { tag, attributes in
                guard tag == "Relationship", let id = attributes["Id"], let target = attributes["Target"] else { return }
                let full = target.hasPrefix("/") ? String(target.dropFirst()) : folder + "/" + target
                var parts: [Substring] = []
                for piece in full.split(separator: "/") where piece != "." {
                    if piece == ".." { _ = parts.popLast() } else { parts.append(piece) }
                }
                list.append((id, attributes["Type"] ?? "", parts.joined(separator: "/")))
            })
            return list
        }
    }

    private static func withArchive(_ file: URL, _ body: (Archive) async throws -> String) async throws -> String {
        // unzip은 파일 이름의 대괄호도 패턴으로 읽으므로 안전한 이름의 사본으로 연다.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("filedunk-\(UUID().uuidString).zip")
        try FileManager.default.copyItem(at: file, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        let run = { (arguments: [String]) in
            await ProcessRunner.capture(executable: URL(fileURLWithPath: "/usr/bin/unzip"), arguments: arguments, timeout: 20)
        }
        guard let names = await run(["-Z1", copy.path]), names.exitCode == 0,
              let totals = await run(["-Zt", copy.path])?.stdout else {
            throw FileDunkError(L("\(file.lastPathComponent)을 열지 못했습니다. 암호가 걸렸거나 손상된 파일일 수 있습니다"))
        }
        // "N files, M bytes uncompressed, ..."
        let words = totals.split { " ,".contains($0) }
        guard let index = words.firstIndex(of: "bytes"), index > 0, let size = Int(words[index - 1]), size <= sizeLimit else {
            throw FileDunkError(L("\(file.lastPathComponent)의 압축을 풀면 너무 큽니다"))
        }
        return try await body(Archive(url: copy, names: Set(names.stdout.components(separatedBy: "\n"))))
    }

    // MARK: 엑셀

    private static func xlsx(_ archive: Archive) async throws -> String {
        guard let book = try await archive.xml("xl/workbook.xml") else { throw FileDunkError(L("엑셀 문서가 아닙니다")) }
        var sheets: [(name: String, id: String, hidden: Bool)] = []
        var from1904 = false
        try XML.read(book, start: { tag, a in
            if tag == "sheet" { sheets.append((a["name"] ?? "", a["id"] ?? "", (a["state"] ?? "visible") != "visible")) }
            if tag == "workbookPr" { from1904 = ["1", "true"].contains(a["date1904"] ?? "") }
        })
        let paths = Dictionary(try await archive.relations(of: "xl/workbook.xml").map { ($0.id, $0.path) }, uniquingKeysWith: { a, _ in a })

        var shared: [String] = []
        if let data = try await archive.xml("xl/sharedStrings.xml") {
            var current = "", inText = false, phonetic = false
            try XML.read(data, start: { tag, _ in
                if tag == "si" { current = "" }
                if tag == "rPh" { phonetic = true }
                inText = tag == "t" && !phonetic
            }, text: { if inText { current += $0 } }, end: { tag in
                if tag == "t" { inText = false }
                if tag == "rPh" { phonetic = false }
                if tag == "si" { shared.append(current) }
            })
        }

        var formats: [Int: String] = [:]
        var styles: [String?] = []
        if let data = try await archive.xml("xl/styles.xml") {
            var inCells = false
            try XML.read(data, start: { tag, a in
                if tag == "numFmt", let id = Int(a["numFmtId"] ?? "") { formats[id] = a["formatCode"] }
                if tag == "cellXfs" { inCells = true }
                if tag == "xf" && inCells {
                    let id = Int(a["numFmtId"] ?? "") ?? 0
                    styles.append(formats[id] ?? ExcelDate.builtIn[id])
                }
            }, end: { if $0 == "cellXfs" { inCells = false } })
        }

        var output: [String] = []
        for sheet in sheets {
            guard let path = paths[sheet.id], let data = try await archive.xml(path) else { continue }
            output.append((sheet.hidden ? L("## 시트: \(sheet.name) (숨김)") : L("## 시트: \(sheet.name)")) + L("\n행\tA열부터"))
            var row = "", cells: [String] = [], reference = "", type = "", style = 0
            var value = "", formula = "", collecting = ""
            try XML.read(data, start: { tag, a in
                switch tag {
                case "row": row = a["r"] ?? ""; cells = []
                case "c": reference = a["r"] ?? ""; type = a["t"] ?? ""; style = Int(a["s"] ?? "") ?? 0; value = ""; formula = ""
                case "v", "f", "t": collecting = tag
                default: break
                }
            }, text: { text in
                if collecting == "f" { formula += text } else if !collecting.isEmpty { value += text }
            }, end: { tag in
                switch tag {
                case "v", "f", "t": collecting = ""
                case "c":
                    var shown = value
                    if type == "s" { shown = Int(value).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? value }
                    else if type == "b" { shown = value == "1" ? "TRUE" : "FALSE" }
                    else if type.isEmpty || type == "n", styles.indices.contains(style), let format = styles[style], let number = Double(value) {
                        shown = ExcelDate.string(number, format: format, from1904: from1904) ?? value
                    }
                    if value.isEmpty && !formula.isEmpty { shown = "=" + formula }
                    guard !shown.isEmpty else { return }
                    shown = shown.split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
                    let column = columnIndex(reference) ?? cells.count
                    // 아주 멀리 떨어진 칸까지 빈칸으로 채우지 않는다.
                    if column - cells.count > 200 { cells.append("[\(reference)] \(shown)") } else {
                        while cells.count < column { cells.append("") }
                        cells.append(shown)
                    }
                case "row": if !cells.isEmpty { output.append(row + "\t" + cells.joined(separator: "\t")) }
                default: break
                }
            })
        }
        return output.joined(separator: "\n")
    }

    static func columnIndex(_ reference: String) -> Int? {
        let letters = reference.prefix { $0.isLetter }.uppercased()
        guard !letters.isEmpty, letters.count <= 3 else { return nil }
        var number = 0
        for scalar in letters.unicodeScalars {
            guard (65...90).contains(scalar.value) else { return nil }
            number = number * 26 + Int(scalar.value) - 64
        }
        return number - 1
    }

    // MARK: 파워포인트

    private static func pptx(_ archive: Archive) async throws -> String {
        guard let main = try await archive.xml("ppt/presentation.xml") else { throw FileDunkError(L("파워포인트 문서가 아닙니다")) }
        var order: [String] = []
        try XML.read(main, start: { tag, a in if tag == "sldId", let id = a["r:id"] { order.append(id) } })
        let paths = Dictionary(try await archive.relations(of: "ppt/presentation.xml").map { ($0.id, $0.path) }, uniquingKeysWith: { a, _ in a })
        var output: [String] = []
        for (index, id) in order.enumerated() {
            guard let path = paths[id], let data = try await archive.xml(path) else { continue }
            output.append(L("## 슬라이드 \(index + 1)") + "\n" + (try paragraphs(data)))
            if let notes = try await archive.relations(of: path).first(where: { $0.type.hasSuffix("/notesSlide") }),
               let data = try await archive.xml(notes.path) {
                let text = try paragraphs(data)
                if !text.isEmpty { output.append(L("[발표자 노트]") + "\n" + text) }
            }
        }
        return output.joined(separator: "\n\n")
    }

    // MARK: 한글 (hwpx)

    private static func hwpx(_ archive: Archive) async throws -> String {
        let sections = archive.names.compactMap { name -> (Int, String)? in
            guard name.hasPrefix("Contents/section"), name.hasSuffix(".xml") else { return nil }
            return Int(name.dropFirst(16).dropLast(4)).map { ($0, name) }
        }.sorted { $0.0 < $1.0 }
        guard !sections.isEmpty else { throw FileDunkError(L("한글 문서가 아닙니다")) }
        var output: [String] = []
        for (_, name) in sections {
            guard let data = try await archive.xml(name) else { continue }
            output.append(try paragraphs(data))
        }
        return output.joined(separator: "\n\n")
    }

    /// 문단은 줄로, 표는 행마다 한 줄에 칸을 | 로 나눠 적는다. pptx와 hwpx가 같은 태그 이름을 쓴다.
    static func paragraphs(_ data: Data) throws -> String {
        var output = "", inText = false, cell = 0, skipping = 0
        try XML.read(data, start: { tag, a in
            switch tag {
            case "t": inText = true
            case "tc": cell += 1
            case "tab": output += "\t"
            case "lineBreak", "br": output += cell > 0 ? " " : "\n"
            // 노트의 쪽 번호 칸 같은 자동 값
            case "fld": skipping += 1
            default: break
            }
        }, text: { if inText && skipping == 0 { output += $0 } }, end: { tag in
            switch tag {
            case "t": inText = false
            case "fld": skipping -= 1
            case "p": output += cell > 0 ? " " : "\n"
            case "tc": cell -= 1; output += "| "
            case "tr": output += cell > 0 ? " " : "\n"
            default: break
            }
        })
        return output.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

enum ExcelDate {
    static let builtIn: [Int: String] = [14: "yyyy-mm-dd", 15: "d-mmm-yy", 16: "d-mmm", 17: "mmm-yy", 18: "h:mm", 19: "h:mm:ss",
                                         20: "h:mm", 21: "h:mm:ss", 22: "yyyy-mm-dd h:mm", 45: "mm:ss", 46: "[h]:mm:ss", 47: "mm:ss"]

    /// 날짜나 시각 서식이면 읽을 수 있는 글자로, 아니면 nil.
    static func string(_ value: Double, format: String, from1904: Bool) -> String? {
        let lower = format.lowercased()
        let elapsed = lower.range(of: #"\[(h+|m+|s+)\]"#, options: .regularExpression) != nil
        let bare = lower.replacingOccurrences(of: #""[^"]*"|\\.|_.|\*.|\[[^\]]*\]"#, with: "", options: .regularExpression)
        guard elapsed || (bare != "general" && bare.contains { "ymdhs".contains($0) }), value >= 0, value < 2_958_466 else { return nil }
        let seconds = Int((value * 86400).rounded())
        let clock = { (hours: Int) in
            String(format: "%02d:%02d", hours, seconds % 3600 / 60) + (seconds % 60 == 0 ? "" : String(format: ":%02d", seconds % 60))
        }
        if elapsed { return clock(seconds / 3600) }
        if value < 1 { return clock(seconds / 3600 % 24) }
        // 1970-01-01까지의 일수. 1900년 방식은 60일 이전이 하루 어긋나 있다.
        let days = seconds / 86400 - (from1904 ? 24107 : 25569) + (!from1904 && value < 60 ? 1 : 0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(days) * 86400))
        let day = String(format: "%04d-%02d-%02d", date.year!, date.month!, date.day!)
        return seconds % 86400 == 0 ? day : day + " " + clock(seconds / 3600 % 24)
    }
}

/// 태그 이름의 접두어를 떼고 알려 주는 작은 XML 읽기 도구. 외부 개체는 불러오지 않는다.
final class XML: NSObject, XMLParserDelegate {
    private let start: (String, [String: String]) -> Void
    private let text: (String) -> Void
    private let end: (String) -> Void

    private init(_ start: @escaping (String, [String: String]) -> Void, _ text: @escaping (String) -> Void, _ end: @escaping (String) -> Void) {
        self.start = start; self.text = text; self.end = end
    }

    static func read(_ data: Data, start: @escaping (String, [String: String]) -> Void = { _, _ in },
                     text: @escaping (String) -> Void = { _ in }, end: @escaping (String) -> Void = { _ in }) throws {
        let reader = XML(start, text, end)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse() else { throw FileDunkError(L("문서 안의 내용을 읽지 못했습니다. 암호가 걸렸거나 손상된 파일일 수 있습니다")) }
    }

    private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        var all = attributes
        // r:id 는 id 로도 찾을 수 있게 한다. 같은 이름의 속성이 있으면 그대로 둔다.
        for (key, value) in attributes where key.contains(":") && all[local(key)] == nil { all[local(key)] = value }
        start(local(name), all)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text(string) }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { text(String(decoding: block, as: UTF8.self)) }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { end(local(name)) }
}
