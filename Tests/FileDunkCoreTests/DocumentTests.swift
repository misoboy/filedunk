import Compression
import Foundation
import Testing
@testable import FileDunkCore

// 남의 문서를 저장소에 넣지 않으려고 시험할 문서를 여기서 직접 만든다.

private func withFolder(_ body: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("filedunk-doc-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await body(folder)
}

private func run(_ tool: String, _ arguments: [String]) async throws {
    let out = await ProcessRunner.capture(executable: URL(fileURLWithPath: tool), arguments: arguments, timeout: 30)
    try #require(out?.exitCode == 0, "\(tool) \(out?.stderr ?? "")")
}

/// 안에 든 파일 이름과 XML로 압축 문서를 만든다.
private func archive(_ folder: URL, _ name: String, _ parts: [String: String]) async throws -> URL {
    let root = folder.appendingPathComponent("parts-\(UUID().uuidString)"), file = folder.appendingPathComponent(name)
    for (path, xml) in parts {
        let part = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
        try xml.write(to: part, atomically: true, encoding: .utf8)
    }
    let packed = folder.appendingPathComponent("\(UUID().uuidString).zip")
    try await run("/bin/sh", ["-c", "cd \"$1\" && /usr/bin/zip -qr \"$2\" .", "sh", root.path, packed.path])
    try FileManager.default.moveItem(at: packed, to: file)
    return file
}

private func relations(_ items: [(String, String, String)]) -> String {
    "<Relationships>" + items.map { "<Relationship Id=\"\($0.0)\" Type=\"http://x/\($0.1)\" Target=\"\($0.2)\"/>" }.joined() + "</Relationships>"
}

@Test func readsExcel() async throws {
    try await withFolder { folder in
        let parts = [
            "xl/workbook.xml": """
            <workbook xmlns:r="r"><workbookPr/><sheets><sheet name="매출" sheetId="1" r:id="rId1"/>
            <sheet name="메모" sheetId="2" state="hidden" r:id="rId2"/></sheets></workbook>
            """,
            "xl/_rels/workbook.xml.rels": relations([("rId1", "worksheet", "worksheets/sheet1.xml"), ("rId2", "worksheet", "/xl/worksheets/sheet2.xml")]),
            // 읽는 법(rPh)은 본문이 아니다.
            "xl/sharedStrings.xml": "<sst><si><t>품목</t></si><si><r><t>사</t></r><r><t>과</t></r><rPh><t>읽는법</t></rPh></si></sst>",
            "xl/styles.xml": """
            <styleSheet><numFmts><numFmt numFmtId="164" formatCode="yyyy-mm-dd"/></numFmts><cellStyleXfs><xf numFmtId="14"/></cellStyleXfs>
            <cellXfs><xf numFmtId="0"/><xf numFmtId="164"/><xf numFmtId="18"/></cellXfs></styleSheet>
            """,
            "xl/worksheets/sheet1.xml": """
            <worksheet><sheetData>
            <row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="inlineStr"><is><t>두 줄\n글</t></is></c></row>
            <row r="3"><c r="A3" t="s"><v>1</v></c><c r="B3" s="1"><v>46357</v></c><c r="C3" s="2"><v>0.5</v></c><c r="D3" t="b"><v>1</v></c>
            <c r="E3"><f>SUM(A1:A2)</f></c><c r="F3"><f>1+1</f><v>2</v></c><c r="ZZ3"><v>9</v></c></row>
            </sheetData></worksheet>
            """,
            "xl/worksheets/sheet2.xml": "<worksheet><sheetData><row r=\"1\"><c r=\"A1\"><v>7</v></c></row></sheetData></worksheet>",
        ]
        // 대괄호가 든 이름도 열려야 한다.
        let text = try await Extractor.text(of: try await archive(folder, "장부 [1].xlsx", parts))
        #expect(text == """
        ## 시트: 매출
        행\tA열부터
        1\t품목\t\t두 줄 글
        3\t사과\t2026-12-01\t12:00\tTRUE\t=SUM(A1:A2)\t2\t[ZZ3] 9
        ## 시트: 메모 (숨김)
        행\tA열부터
        1\t7
        """)
        var old = parts
        old["xl/workbook.xml"] = parts["xl/workbook.xml"]!.replacingOccurrences(of: "<workbookPr/>", with: "<workbookPr date1904=\"1\"/>")
        #expect(try await Extractor.text(of: try await archive(folder, "1904.xlsx", old)).contains("2030-12-02"))
    }
}

@Test func readsPowerPointInSlideOrder() async throws {
    try await withFolder { folder in
        let slide = { (body: String) in "<p:sld xmlns:p=\"p\" xmlns:a=\"a\">\(body)</p:sld>" }
        let file = try await archive(folder, "발표.pptx", [
            "ppt/presentation.xml": "<p:presentation xmlns:p=\"p\" xmlns:r=\"r\"><p:sldIdLst><p:sldId id=\"256\" r:id=\"rId9\"/><p:sldId id=\"257\" r:id=\"rId3\"/></p:sldIdLst></p:presentation>",
            "ppt/_rels/presentation.xml.rels": relations([("rId3", "slide", "slides/slide1.xml"), ("rId9", "slide", "./slides/slide2.xml")]),
            "ppt/slides/slide1.xml": slide("<a:p><a:r><a:t>마지막</a:t></a:r><a:br/><a:r><a:t>장</a:t></a:r></a:p>"),
            "ppt/slides/slide2.xml": slide("""
            <a:p><a:r><a:t>첫 장</a:t></a:r></a:p><a:tbl><a:tr><a:tc><a:p><a:r><a:t>가</a:t></a:r></a:p></a:tc>
            <a:tc><a:p><a:r><a:t>나</a:t></a:r></a:p></a:tc></a:tr></a:tbl>
            """),
            "ppt/slides/_rels/slide2.xml.rels": relations([("rId1", "notesSlide", "../notesSlides/notesSlide1.xml")]),
            "ppt/notesSlides/notesSlide1.xml": slide("<a:p><a:r><a:t>천천히 말하기</a:t></a:r></a:p><a:p><a:fld><a:t>12</a:t></a:fld></a:p>"),
        ])
        #expect(try await Extractor.text(of: file) == "## 슬라이드 1\n첫 장\n가 | 나 |\n\n[발표자 노트]\n천천히 말하기\n\n## 슬라이드 2\n마지막\n장")
    }
}

@Test func readsHwpxSectionsInOrder() async throws {
    try await withFolder { folder in
        let section = { (text: String) in "<hs:sec xmlns:hs=\"s\" xmlns:hp=\"p\"><hp:p><hp:run><hp:t>\(text)</hp:t></hp:run></hp:p></hs:sec>" }
        let file = try await archive(folder, "문서.hwpx", ["Contents/section0.xml": section("처음"), "Contents/section10.xml": section("끝"),
                                                       "Contents/section2.xml": section("가운데<hp:tab/>탭"), "Contents/header.xml": "<x/>"])
        #expect(try await Extractor.text(of: file) == "처음\n\n가운데\t탭\n\n끝")
    }
}

@Test func readsWordFamily() async throws {
    try await withFolder { folder in
        let source = folder.appendingPathComponent("원본.txt")
        try "회의록\n결정 사항은 두 가지다.".write(to: source, atomically: true, encoding: .utf8)
        for ext in ["docx", "doc", "rtf", "odt"] {
            let file = folder.appendingPathComponent("문서.\(ext)")
            try await run("/usr/bin/textutil", ["-convert", ext, "-encoding", "UTF-8", "-inputencoding", "UTF-8", "-output", file.path, source.path])
            #expect(try await Extractor.text(of: file).contains("결정 사항은 두 가지다."), "\(ext)")
        }
        await #expect(throws: FileDunkError.self) { try await Extractor.text(of: folder.appendingPathComponent("없음.docx")) }
    }
}

@Test func wrongArchivesFailWithReason() async throws {
    try await withFolder { folder in
        for ext in ["xlsx", "pptx", "hwpx"] {
            let empty = try await archive(folder, "다른 문서.\(ext)", ["a.xml": "<a/>"])
            await #expect(throws: FileDunkError.self) { try await Extractor.text(of: empty) }
            let junk = folder.appendingPathComponent("깨짐.\(ext)")
            try Data("not a zip".utf8).write(to: junk)
            await #expect(throws: FileDunkError("깨짐.\(ext)을 열지 못했습니다. 암호가 걸렸거나 손상된 파일일 수 있습니다")) { try await Extractor.text(of: junk) }
        }
        let broken = try await archive(folder, "xml.hwpx", ["Contents/section0.xml": "<a><b></a>"])
        await #expect(throws: FileDunkError.self) { try await Extractor.text(of: broken) }
        let blank = try await archive(folder, "빈.hwpx", ["Contents/section0.xml": "<a/>"])
        await #expect(throws: FileDunkError("빈.hwpx에 읽을 글자가 없습니다")) { try await Extractor.text(of: blank) }
    }
}

// MARK: 한글

private extension [UInt8] {
    mutating func add16(_ value: Int) { append(UInt8(value & 255)); append(UInt8(value >> 8 & 255)) }
    mutating func add32(_ value: Int) { add16(value & 0xFFFF); add16(value >> 16 & 0xFFFF) }
    mutating func set32(_ value: Int, at index: Int) { for shift in 0..<4 { self[index + shift] = UInt8(value >> (shift * 8) & 255) } }
    func padded(_ unit: Int) -> [UInt8] { self + [UInt8](repeating: 0, count: (unit - count % unit) % unit) }
}

private func record(_ tag: Int, _ level: Int, _ body: [UInt8]) -> [UInt8] {
    var output: [UInt8] = []
    output.add32(tag | level << 10 | Swift.min(body.count, 0xFFF) << 20)
    if body.count >= 0xFFF { output.add32(body.count) }
    return output + body
}
private func words(_ units: [UInt16]) -> [UInt8] { units.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] } }
private func paragraph(_ text: String, _ level: Int = 1) -> [UInt8] { record(67, level, words(Array(text.utf16) + [13])) }
private func cell(row: Int) -> [UInt8] { record(72, 2, [UInt8](repeating: 0, count: 10) + [UInt8(row), 0] + [UInt8](repeating: 0, count: 20)) }

private func deflate(_ input: [UInt8]) -> [UInt8] {
    var output = [UInt8](repeating: 0, count: input.count + 1024)
    let size = compression_encode_buffer(&output, output.count, input, input.count, nil, COMPRESSION_ZLIB)
    return Array(output[0..<size])
}

/// 스트림 몇 개가 든 OLE 복합 문서. 4096바이트보다 작은 것은 작은 구역에 모은다.
private func compound(_ streams: [(String, [UInt8])]) -> Data {
    let end = 0xFFFF_FFFE
    var fat = [0xFFFF_FFFD], sectors: [UInt8] = [], mini: [UInt8] = [], miniFat: [Int] = []
    func place(_ data: [UInt8]) -> Int {
        guard !data.isEmpty else { return end }
        let start = fat.count, body = data.padded(512), count = body.count / 512
        for index in 0..<count { fat.append(index == count - 1 ? end : start + index + 1) }
        sectors += body
        return start
    }
    var entries: [(String, Int, Int, Int)] = []
    for (name, data) in streams {
        if data.count >= 4096 { entries.append((name, 2, place(data), data.count)); continue }
        let start = miniFat.count, body = data.padded(64), count = body.count / 64
        for index in 0..<count { miniFat.append(index == count - 1 ? end : start + index + 1) }
        mini += body
        entries.append((name, 2, count == 0 ? end : start, data.count))
    }
    entries.insert(("Root Entry", 5, place(mini), mini.count), at: 0)
    var table: [UInt8] = []
    miniFat.forEach { table.add32($0) }
    let miniStart = place(table + [UInt8](repeating: 255, count: (512 - table.count % 512) % 512))
    var directory: [UInt8] = []
    for (name, type, start, size) in entries {
        var entry = words(Array(name.utf16))
        let length = entry.count + 2
        entry += [UInt8](repeating: 0, count: 128 - entry.count)
        entry[64] = UInt8(length); entry[66] = UInt8(type)
        entry.set32(start, at: 116); entry.set32(size, at: 120)
        directory += entry
    }
    let directoryStart = place(directory)
    var header: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] + [UInt8](repeating: 0, count: 504)
    header[30] = 9
    for (at, value) in [(44, 1), (48, directoryStart), (56, 4096), (60, miniStart), (68, end)] { header.set32(value, at: at) }
    for index in 0..<109 { header.set32(index == 0 ? 0 : 0xFFFF_FFFF, at: 76 + index * 4) }
    var first: [UInt8] = []
    for index in 0..<128 { first.add32(index < fat.count ? fat[index] : 0xFFFF_FFFF) }
    precondition(fat.count <= 128)
    return Data(header + first + sectors)
}

private func hangul(flags: UInt8, _ sections: [[UInt8]]) -> Data {
    var header = Array("HWP Document File".utf8).padded(256)
    header[36] = flags
    return compound([("FileHeader", header)] + sections.enumerated().map { ("Section\($0.offset)", flags & 1 != 0 ? deflate($0.element) : $0.element) })
}

@Test func readsHangul() async throws {
    // 탭은 여덟 칸을 쓰고, 그림 자리는 건너뛴다.
    let special = record(67, 1, words([0xAC00, 9, 0, 0, 0, 0, 0, 0, 9, 0xB098, 24, 0xB2E4, 30, 11, 1, 1, 1, 1, 1, 1, 11, 0xB77C, 0, 13]))
    let long = String(repeating: "긴 문단 ", count: 900)
    let first = paragraph("제목") + special + record(77, 2, [0]) + cell(row: 0) + paragraph("이름", 2) + cell(row: 0) + paragraph("값", 2)
        + cell(row: 1) + paragraph("사과", 2) + cell(row: 1) + paragraph("3", 2) + paragraph("표 다음") + paragraph(long)
    for flags in [UInt8(0), 1] {
        let text = try HWP.text(hangul(flags: flags, [first, paragraph("둘째 구역")]))
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        #expect(lines == ["제목", "가\t나-다 라", "이름 | 값 |", "사과 | 3 |", "표 다음", long.trimmingCharacters(in: .whitespaces), "둘째 구역"])
    }
    try await withFolder { folder in
        let file = folder.appendingPathComponent("a.hwp")
        try hangul(flags: 1, [paragraph("파일로 읽기")]).write(to: file)
        #expect(try await Extractor.text(of: file).contains("파일로 읽기"))
    }
}

@Test func lockedOrDamagedHangulExplainsWhy() {
    let body = paragraph("비밀")
    #expect(throws: FileDunkError("암호가 걸린 한글 문서입니다")) { try HWP.text(hangul(flags: 2, [body])) }
    #expect(throws: FileDunkError("배포용으로 잠근 한글 문서는 읽지 못합니다")) { try HWP.text(hangul(flags: 4, [body])) }
    #expect(throws: FileDunkError("한글 문서의 본문을 찾지 못했습니다")) { try HWP.text(hangul(flags: 0, [])) }
    #expect(throws: FileDunkError("한글 문서가 아닙니다")) { try HWP.text(compound([("Other", [1, 2, 3])])) }
    #expect(throws: FileDunkError("압축을 풀면 너무 큽니다")) { try HWP.inflate(deflate([UInt8](repeating: 7, count: 200_000)), limit: 1000) }
    #expect(throws: FileDunkError.self) { try HWP.inflate([0xFF, 0xFF, 0xFF], limit: 1000) }
    // 어디가 깨져도 멈추거나 죽지 않고 끝나야 한다.
    let whole = hangul(flags: 1, [body, paragraph(String(repeating: "가나다라", count: 2000))])
    for index in stride(from: 8, to: whole.count, by: 7) {
        var broken = whole
        broken[index] ^= 0xFF
        _ = try? HWP.text(broken)
    }
    for size in stride(from: 0, to: whole.count, by: 97) { _ = try? HWP.text(whole.prefix(size)) }
}
