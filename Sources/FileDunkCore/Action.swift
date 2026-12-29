import Foundation

public struct FileDunkError: Error, LocalizedError, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum FileKind: String, Sendable, CaseIterable {
    case text, document, pdf, image, other

    static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "gif", "webp"]
    /// 글자만 뽑아 넘기는 문서.
    static let documentTypes: Set<String> = ["docx", "doc", "rtf", "odt", "xlsx", "pptx", "hwp", "hwpx"]
    /// 내용을 열어 보지 않아도 글자 파일로 보는 것들.
    static let textTypes: Set<String> = [
        "txt", "log", "out", "err", "trace", "har", "md", "csv", "tsv", "json", "xml", "yaml", "yml", "toml", "ini", "conf",
        "properties", "env", "tf", "tfvars", "srt", "html", "css", "diff", "patch", "sql", "sh", "swift", "java", "kt", "py",
        "js", "jsx", "tsx", "go", "rs", "c", "cpp", "h", "cs", "rb", "php",
    ]
    static let binaryTypes: Set<String> = [
        "zip", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "iso", "jar", "war", "class", "exe", "dll",
        "so", "dylib", "o", "a", "bin", "app", "mp3", "wav", "m4a", "flac", "mp4", "mov", "mkv", "avi", "webm",
        "heic", "tiff", "tif", "bmp", "psd", "icns", "ico", "xls", "ppt",
        "key", "numbers", "pages", "sqlite", "db", "hprof", "ttf", "otf", "woff", "woff2", "p12", "pfx",
    ]

    public static func of(_ url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return .pdf }
        if imageTypes.contains(ext) { return .image }
        if documentTypes.contains(ext) { return .document }
        return binaryTypes.contains(ext) ? .other : .text
    }

    /// 모르는 확장자는 앞부분을 읽어 글자 파일인지 확인한다. 읽을 수 없으면 확장자로만 판단한다.
    public static func detect(_ url: URL) -> FileKind {
        let kind = of(url)
        guard kind == .text, !textTypes.contains(url.pathExtension.lowercased()) else { return kind }
        return looksBinary(url) ? .other : .text
    }

    static func looksBinary(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue { return true }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let head = [UInt8]((try? handle.read(upToCount: 8192)) ?? Data())
        // UTF-16 글자 파일에는 0이 들어 있다.
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) { return false }
        return head.contains(0)
    }
}

/// 도넛 한 조각. 텍스트 파일 하나로 정의하고, 파일이 권한을 올릴 수는 없다.
public struct FileDunkAction: Sendable, Equatable, Identifiable {
    public enum Engine: String, Sendable { case agent, redact }
    public var id: String
    public var name: String
    public var icon: String
    public var engine: Engine
    public var kinds: Set<FileKind>
    public var extensions: Set<String>
    /// 종류로는 맞아도 띄우지 않을 확장자. 파일에는 `!.확장자`로 적는다.
    public var excluded: Set<String> = []
    public var minFiles: Int
    /// 여러 개를 놓아도 파일마다 따로 돌려 결과를 하나씩 만든다.
    public var perFile = false
    /// 결과에 이 순서로 꼭 들어갈 제목. 비어 있으면 구성을 정하지 않는다.
    public var sections: [String] = []
    /// 결과 맨 위에 하나를 골라 적을 판정. 확실한 것부터 적고, 마지막은 자료가 부족하다는 뜻이다.
    public var states: [String] = []
    public var prompt: String

    public init(id: String, name: String, icon: String = "sparkles", engine: Engine = .agent,
                kinds: Set<FileKind> = [], extensions: Set<String> = [], minFiles: Int = 1,
                prompt: String = "") {
        self.id = id; self.name = name; self.icon = icon; self.engine = engine; self.kinds = kinds
        self.extensions = extensions; self.minFiles = minFiles; self.prompt = prompt
    }

    /// `parse`로 다시 읽을 수 있는 텍스트.
    public var source: String {
        let line = { (text: String) in text.components(separatedBy: .newlines).joined(separator: " ") }
        let match = FileKind.allCases.filter(kinds.contains).map(\.rawValue) + extensions.sorted().map { "." + $0 }
            + excluded.sorted().map { "!." + $0 }
        var fields = ["name: \(line(name))", "icon: \(line(icon))", "match: \(match.joined(separator: ", "))"]
        if engine != .agent { fields.append("engine: \(engine.rawValue)") }
        if perFile { fields.append("per-file: yes") }
        if minFiles > 1 { fields.append("min-files: \(minFiles)") }
        if !states.isEmpty { fields.append("states: \(line(states.joined(separator: ", ")))") }
        if !sections.isEmpty { fields.append("sections: \(line(sections.joined(separator: ", ")))") }
        return "---\n\(fields.joined(separator: "\n"))\n---\n\(prompt)\n"
    }

    public func accepts(_ urls: [URL]) -> Bool {
        guard urls.count >= minFiles, !urls.isEmpty else { return false }
        let earlier = previous(in: urls)
        return urls.allSatisfy {
            let ext = $0.pathExtension.lowercased()
            return earlier.contains($0) || !excluded.contains(ext) && (extensions.contains(ext) || kinds.contains(FileKind.of($0)))
        }
    }

    /// 자료와 함께 놓은 이 지시문의 이전 결과. 이름 규칙 `원본.지시문이름.md`, `원본.지시문이름 2.md`로 알아본다.
    /// 결과만 놓았거나 파일마다 따로 처리하는 지시문이면 보통 파일로 다룬다.
    public func previous(in urls: [URL]) -> [URL] {
        guard engine == .agent, !perFile else { return [] }
        let found = urls.filter { url in
            guard url.pathExtension.lowercased() == "md" else { return false }
            let stem = url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: " [0-9]+$", with: "", options: .regularExpression)
            return stem.hasSuffix("." + name.replacingOccurrences(of: "/", with: "-"))
        }
        return urls.count - found.count >= minFiles ? found : []
    }

    static func list(_ text: String) -> [String] {
        text.split(whereSeparator: { ",\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// 형식: `---` 사이에 `이름: 값` 줄, 그 아래는 프롬프트.
    public static func parse(_ source: String, id: String) throws -> FileDunkAction {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" })
        else { throw FileDunkError(L("\(id): 맨 위에 --- 로 감싼 설정이 필요합니다")) }

        var fields: [String: String] = [:]
        for line in lines[1..<end] {
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard let name = fields["name"], !name.isEmpty else { throw FileDunkError(L("\(id): name이 없습니다")) }
        guard let engine = Engine(rawValue: fields["engine"] ?? "agent") else {
            throw FileDunkError(L("\(id): engine은 agent 또는 redact만 됩니다"))
        }
        var kinds: Set<FileKind> = []
        var extensions: Set<String> = []
        var excluded: Set<String> = []
        for raw in (fields["match"] ?? "text, document, pdf, image").split(separator: ",") {
            let item = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if item.isEmpty { continue }
            if item.hasPrefix("!."), item.count > 2 { excluded.insert(String(item.dropFirst(2))); continue }
            if FileKind.of(URL(fileURLWithPath: "/x" + item)) == .other, item.hasPrefix(".") {
                throw FileDunkError(L("\(id): \(item) 파일은 아직 읽지 못합니다"))
            }
            if item.hasPrefix("."), item.count > 1 { extensions.insert(String(item.dropFirst())) }
            else if let kind = FileKind(rawValue: item), kind != .other { kinds.insert(kind) }
            else { throw FileDunkError(L("\(id): match의 \(item)을 알 수 없습니다")) }
        }
        if kinds.isEmpty && extensions.isEmpty { throw FileDunkError(L("\(id): 파일 종류가 비어 있습니다")) }
        let prompt = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if engine == .agent && prompt.isEmpty { throw FileDunkError(L("\(id): 프롬프트가 비어 있습니다")) }
        var action = FileDunkAction(id: id, name: name, icon: fields["icon"] ?? "sparkles", engine: engine, kinds: kinds,
                          extensions: extensions, minFiles: max(1, Int(fields["min-files"] ?? "") ?? 1), prompt: prompt)
        action.excluded = excluded
        action.sections = list(fields["sections"] ?? "")
        action.states = list(fields["states"] ?? "")
        // 여러 파일을 함께 봐야 하는 지시문은 나눌 수 없다.
        action.perFile = ["yes", "true"].contains(fields["per-file"]?.lowercased() ?? "") && action.minFiles == 1 && engine == .agent
        return action
    }
}

public enum ActionLibrary {
    public static let maxSlices = 8

    static let builtInSources: [(String, String)] = [
        ("summary", """
        ---
        name: 요약
        icon: text.alignleft
        match: text, document, pdf, image
        sections: 결론, 핵심 내용, 할 일과 날짜
        ---
        파일을 읽고 요약해 줘. 결론은 한 줄, 핵심 내용은 3~7개로 써 줘.
        파일이 여러 개면 결론은 전체를 묶어 쓰고, 핵심 내용은 파일별로 나눠 줘.
        """),
        ("root-cause", """
        ---
        name: 원인 분석
        icon: stethoscope
        match: image, .log, .out, .err, .trace, .har, .txt
        states: 원인 확인됨, 유력함, 자료 부족
        sections: 유력한 원인, 근거, 시간 순서, 부족한 자료, 다음에 확인할 것
        ---
        장애나 오류의 원인을 찾아 줘. 큰 파일은 먼저 오류를 검색해 필요한 부분만 읽어.
        근거에는 파일 이름과 줄 번호, 원문 인용을 넣어 줘. 확인된 사실과 추측을 구분해 줘.
        자료가 원인을 직접 보여 줄 때만 원인 확인됨, 추론이 섞이면 유력함, 원인을 고를 수 없으면 자료 부족으로 판정해 줘.
        판정은 근본 원인을 두고 해. 오류가 난 직접 이유만 알고 왜 그렇게 됐는지 모르면 원인 확인됨이 아니라 자료 부족이야.
        부족한 자료에는 무엇이 더 있으면 가릴 수 있는지 파일이나 명령 이름, 시간대까지 구체적으로 적어 줘.
        """),
        ("review", """
        ---
        name: 코드 리뷰
        icon: chevron.left.forwardslash.chevron.right
        match: .swift, .java, .kt, .py, .js, .ts, .tsx, .jsx, .go, .rs, .c, .cpp, .h, .cs, .rb, .php, .sh, .sql, .diff, .patch
        sections: 결론, 찾은 문제
        ---
        실제로 문제가 되는 버그와 보안 위험을 찾아 줘. 심각한 순서로, 줄 번호와 어떤 입력에서 어떻게 잘못되는지, 고치는 방법을 적어 줘.
        취향에 가까운 지적은 빼고, 문제가 없으면 없다고 적어 줘.
        """),
        ("config-check", """
        ---
        name: 설정 점검
        icon: gearshape.2
        match: .yaml, .yml, .tf, .tfvars, .toml, .ini, .conf, .properties, .env
        sections: 결론, 찾은 문제, 고친 예
        ---
        설정 파일을 점검해 줘. 잘못된 값, 위험한 설정, 빠진 설정을 심각한 순서로 줄 번호와 함께 적고 고친 예를 보여 줘.
        비밀번호나 키가 있으면 값은 옮기지 말고 위치만 알려 줘.
        """),
        ("table", """
        ---
        name: 표 분석
        icon: tablecells
        match: .csv, .tsv, .xlsx
        sections: 열의 뜻, 눈에 띄는 값과 흐름, 빠지거나 이상한 데이터
        ---
        표의 열이 무엇을 뜻하는지, 눈에 띄는 값과 흐름, 빠지거나 이상한 데이터를 정리해 줘.
        직접 센 숫자와 어림한 숫자를 구분해 줘.
        """),
        ("translate", """
        ---
        name: 번역
        icon: globe
        match: document, pdf, .txt, .md, .srt
        per-file: yes
        ---
        한국어면 영어로, 다른 언어면 한국어로 번역해 줘. 빠뜨리는 내용 없이 원문의 구조를 지켜 줘.
        """),
        ("todo", """
        ---
        name: 할 일 뽑기
        icon: checklist
        match: document, pdf, image, .txt, .md
        sections: 할 일
        ---
        해야 할 일을 체크리스트로 뽑아 줘. 담당자와 기한이 적혀 있으면 같이 쓰고, 없으면 지어내지 말고 미정으로 적어 줘.
        """),
        ("extract-text", """
        ---
        name: 글자 추출
        icon: text.viewfinder
        match: image
        per-file: yes
        ---
        이미지에 보이는 글자를 순서대로 그대로 옮겨 줘. 표는 표로 만들고, 읽기 어려운 부분은 [불명확]으로 표시해 줘.
        """),
        ("compare", """
        ---
        name: 비교
        icon: arrow.left.arrow.right
        match: text, document, pdf
        min-files: 2
        sections: 결론, 차이, 차이의 뜻
        ---
        파일들을 비교해 줘. 차이는 중요한 것부터 표로 보여 주고, 각 차이가 무엇을 뜻하는지 짧게 설명해 줘.
        """),
        ("redact", """
        ---
        name: 비밀값 가리기
        icon: eye.slash
        match: text
        engine: redact
        ---

        """),
    ]

    public static var builtIn: [FileDunkAction] {
        builtInSources.compactMap { id, source in
            guard var action = try? FileDunkAction.parse(source, id: id) else { return nil }
            if Localizer.language == .english, let english = English.actions[id] {
                action.name = english.name
                action.prompt = english.prompt
                action.sections = english.sections
                action.states = english.states
            }
            return action
        }
    }

    /// 내장 작업에 사용자 폴더의 .md 작업을 더한다. 파일 이름이 같으면 사용자 것이 이긴다.
    public static func load(userFolder: URL) -> (actions: [FileDunkAction], problems: [String]) {
        var actions = builtIn
        var problems: [String] = []
        let files = ((try? FileManager.default.contentsOfDirectory(at: userFolder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "md" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            do {
                let id = file.deletingPathExtension().lastPathComponent
                let action = try FileDunkAction.parse(String(contentsOf: file, encoding: .utf8), id: id)
                if let index = actions.firstIndex(where: { $0.id == id }) { actions[index] = action }
                else { actions.append(action) }
            } catch { problems.append(error.localizedDescription) }
        }
        return (actions, problems)
    }

    /// 8개 제한을 세는 단위. 지시문에 직접 적힌 확장자는 따로 센다.
    public struct FileType: Sendable, Equatable, Identifiable {
        public var label: String
        public var ext: String
        public var id: String { ext }

        /// 이 종류를 끌었을 때 뜰 수 있는지. 여러 개 놓아야 뜨는 것도 포함한다.
        public func shows(_ action: FileDunkAction) -> Bool {
            action.accepts(Array(repeating: URL(fileURLWithPath: "/x.\(ext)"), count: 99))
        }
    }

    /// 큰 종류를 대표하는 확장자.
    public static let groups: [String: FileKind] = ["pdf": .pdf, "png": .image, "docx": .document, "filedunk-any": .text]

    /// 사용자가 적은 확장자를 다듬는다. 읽지 못하는 형식이면 이유를 알려 준다.
    public static func cleanExtension(_ text: String) throws -> String {
        let ext = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().drop { $0 == "." }
        guard !ext.isEmpty, ext.count <= 20, ext.allSatisfy({ $0.isLetter || $0.isNumber || "-_+".contains($0) }) else {
            throw FileDunkError(L("확장자는 .vue처럼 글자와 숫자로 적어 주세요"))
        }
        guard FileKind.of(URL(fileURLWithPath: "/x.\(ext)")) != .other else { throw FileDunkError(L(".\(ext) 파일은 아직 읽지 못해요")) }
        return String(ext)
    }

    public static func fileTypes(_ actions: [FileDunkAction], adding custom: [String] = []) -> [FileType] {
        [FileType(label: "PDF", ext: "pdf"), FileType(label: L("이미지"), ext: "png"), FileType(label: L("문서"), ext: "docx"),
         FileType(label: L("그 밖의 텍스트"), ext: "filedunk-any")]
            + Set(actions.flatMap { $0.extensions.union($0.excluded) } + custom).subtracting(groups.keys).sorted().map { FileType(label: "." + $0, ext: $0) }
    }

    /// 한 파일 종류에 켜진 지시문이 최대치를 넘는 곳을 찾는다.
    public static func overLimit(_ actions: [FileDunkAction]) -> [String] {
        fileTypes(actions).filter { type in actions.filter(type.shows).count > maxSlices }.map(\.label)
    }

    public static func matching(_ urls: [URL], in actions: [FileDunkAction]) -> [FileDunkAction] {
        guard urls.allSatisfy({ FileKind.detect($0) != .other }) else { return [] }
        return Array(actions.filter { $0.accepts(urls) }.prefix(maxSlices))
    }
}
