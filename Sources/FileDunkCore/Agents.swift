import Foundation

public enum AgentKind: String, Codable, Sendable, CaseIterable {
    case claude, antigravity, ollama, grok, codex, gemini

    public var label: String {
        switch self {
        case .claude: "Claude"
        case .antigravity: "Antigravity"
        case .ollama: "Ollama"
        case .grok: "Grok"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        }
    }

    var binaries: [String] {
        switch self {
        case .antigravity: ["agy", "antigravity"]
        default: [rawValue]
        }
    }

    /// 놓은 파일 밖을 건드리지 못하게 막는 방법이 있는 에이전트만 고를 수 있다.
    /// claude(2.1.358)와 agy는 실제 실행으로 확인했다. ollama는 도구 없이 글만 주고받는다.
    public var supported: Bool { [.claude, .antigravity, .ollama].contains(self) }

    var inputs: Set<FileKind> { self == .ollama ? [.text, .document] : [.text, .document, .pdf, .image] }

    public var note: String {
        switch self {
        case .claude: L("놓은 파일만 읽어요. 웹, 수정, 명령 실행은 막혀 있어요.")
        case .antigravity: L("놓은 파일만 읽어요. 웹 검색은 끌 수 없어 남아 있어요.")
        case .ollama: L("이 컴퓨터 안에서만 처리해요. 짧은 글자 파일과 문서만 돼요. 실제 실행은 아직 시험 전이에요.")
        case .grok, .codex, .gemini: L("파일 접근을 제한하는 방법을 확인한 뒤 열 예정이에요.")
        }
    }
}

public struct AgentInfo: Sendable, Equatable, Identifiable {
    public enum Status: String, Sendable { case ready, needsLogin, serverDown, unsupported, notInstalled }
    public struct Model: Sendable, Equatable, Identifiable {
        public var id: String
        public var label: String
        /// 고를 수 있는 난이도. 낮은 것부터.
        public var efforts: [String]
        /// 난이도마다 모델 이름이 따로 있는 도구(agy)에서 실제로 넘길 이름.
        public var variants: [String: String]
        public init(_ id: String, _ label: String? = nil, efforts: [String] = [], variants: [String: String] = [:]) {
            self.id = id; self.label = label ?? id; self.efforts = efforts; self.variants = variants
        }
    }
    public static let effortOrder = ["none", "low", "medium", "high", "xhigh", "max"]
    public static func effortLabel(_ effort: String) -> String {
        ["none": L("없음"), "low": L("낮음"), "medium": L("중간"), "high": L("높음"), "xhigh": L("매우 높음"), "max": L("최대")][effort] ?? effort
    }
    /// 모델을 고르지 않았을 때 쓸 수 있는 난이도.
    public var defaultEfforts: [String] = []

    public func efforts(for model: String?) -> [String] {
        guard let model else { return defaultEfforts }
        return models.first { $0.id == model }?.efforts ?? []
    }
    public var kind: AgentKind
    public var status: Status
    public var path: String?
    public var version: String?
    public var models: [Model]
    public var id: String { kind.rawValue }

    public init(kind: AgentKind, status: Status, path: String? = nil, version: String? = nil, models: [Model] = []) {
        self.kind = kind; self.status = status; self.path = path; self.version = version; self.models = models
    }

    public var statusLabel: String {
        switch status {
        case .ready: L("사용 가능")
        case .needsLogin: L("로그인 필요")
        case .serverDown: L("서버 꺼짐")
        case .unsupported: L("설치됨, 지원 준비 중")
        case .notInstalled: L("설치 안 됨")
        }
    }
}

public struct AgentChoice: Sendable, Equatable {
    public var agent: AgentInfo
    public var model: String?
    public var effort: String?

    /// 에이전트, 모델, 난이도는 전역 설정만 따른다. 고르지 않은 것은 에이전트 자체 기본값을 쓴다.
    /// 고른 에이전트를 못 쓰면 다른 회사로 파일을 보내지 않고 멈춘다.
    public static func resolve(settings: FileDunkSettings, agents: [AgentInfo]) throws -> AgentChoice {
        guard let kind = settings.effectiveDefault(agents) else {
            throw FileDunkError(L("쓸 수 있는 에이전트가 없습니다. 설정에서 확인해 주세요"))
        }
        guard let agent = agents.first(where: { $0.kind == kind }), agent.status == .ready else {
            let state = agents.first { $0.kind == kind }?.statusLabel ?? L("확인 안 됨")
            throw FileDunkError(L("\(kind.label)를 쓸 수 없습니다 (\(state)). 설정에서 확인해 주세요"))
        }
        var model = settings.models[kind.rawValue]
        if kind == .ollama && model == nil { model = agent.models.first?.id }
        // 모델이 지원하지 않는 난이도는 넘기지 않는다.
        var effort = settings.efforts[kind.rawValue].flatMap { agent.efforts(for: model).contains($0) ? $0 : nil }
        if let variants = agent.models.first(where: { $0.id == model })?.variants, !variants.isEmpty {
            model = variants[effort ?? "medium"] ?? variants.sorted { $0.key < $1.key }.first?.value
            effort = nil
        }
        return AgentChoice(agent: agent, model: model, effort: effort)
    }
}

public struct AgentDetector: Sendable {
    public var searchPaths: [String]
    public init(searchPaths: [String]) { self.searchPaths = searchPaths }

    /// Finder에서 띄운 앱은 셸 PATH를 못 받으므로 로그인 셸에 물어보고, 알려진 위치를 더한다.
    public static func make() async -> AgentDetector {
        let home = NSHomeDirectory()
        let out = await ProcessRunner.capture(executable: URL(fileURLWithPath: "/bin/zsh"),
                                              arguments: ["-lic", "printf '\\n%s' \"$PATH\""], timeout: 5)
        let shell = out?.stdout.split(separator: "\n").last?.split(separator: ":").map(String.init) ?? []
        let known = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.bun/bin",
                     "\(home)/.npm-global/bin", "\(home)/.grok/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        return AgentDetector(searchPaths: (shell + known).filter { $0.hasPrefix("/") && seen.insert($0).inserted })
    }

    var environment: [String: String] { ProcessRunner.childEnvironment(path: searchPaths.joined(separator: ":")) }

    func locate(_ kind: AgentKind) -> String? {
        for folder in searchPaths {
            for binary in kind.binaries {
                let path = folder + "/" + binary
                var isFolder: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue,
                   FileManager.default.isExecutableFile(atPath: path) { return path }
            }
        }
        return nil
    }

    public func detectAll() async -> [AgentInfo] {
        await withTaskGroup(of: AgentInfo.self) { group in
            for kind in AgentKind.allCases { group.addTask { await detect(kind) } }
            var found: [AgentKind: AgentInfo] = [:]
            for await info in group { found[info.kind] = info }
            return AgentKind.allCases.compactMap { found[$0] }
        }
    }

    func detect(_ kind: AgentKind) async -> AgentInfo {
        let path = locate(kind)
        if kind == .ollama {
            let models = await ollamaModels()
            if path == nil && models == nil { return AgentInfo(kind: kind, status: .notInstalled) }
            return AgentInfo(kind: kind, status: models?.isEmpty == false ? .ready : .serverDown, path: path, models: models ?? [])
        }
        guard let path else { return AgentInfo(kind: kind, status: .notInstalled) }
        @Sendable func call(_ arguments: [String], _ timeout: TimeInterval) async -> ProcessRunner.Output? {
            await ProcessRunner.capture(executable: URL(fileURLWithPath: path), arguments: arguments,
                                        environment: environment, timeout: timeout)
        }
        async let versionOutput = call(["--version"], 8)
        var status = AgentInfo.Status.unsupported
        var models: [AgentInfo.Model] = []
        var defaultEfforts: [String] = []
        switch kind {
        case .claude:
            let loggedIn = await call(["auth", "status"], 10).flatMap { Self.parseClaudeLogin($0.stdout) }
            status = loggedIn == false ? .needsLogin : .ready
            if status == .ready { (models, defaultEfforts) = await claudeModels(path) }
        case .antigravity:
            // 로그인 여부는 종료 코드로만 본다. 출력에는 계정 이름이 있다.
            if await call(["login", "--status"], 10)?.exitCode == 0 {
                models = Self.groupVariants(Self.parseTabbedModels(await call(["models"], 20)?.stdout ?? ""))
            }
            status = models.isEmpty ? .needsLogin : .ready
        case .grok:
            let text = (await call(["models"], 10)?.combined ?? "").lowercased()
            if text.contains("not authenticated") || text.contains("not signed in") { status = .needsLogin }
        case .codex, .gemini, .ollama: break
        }
        let version = await versionOutput?.stdout.split(separator: "\n").first.map(String.init)
        var info = AgentInfo(kind: kind, status: status, path: path, version: version, models: models)
        info.defaultEfforts = defaultEfforts
        return info
    }

    /// 세션을 시작하는 첫 신호의 응답에 모델 목록이 들어 있다. 글을 보내지 않으므로 토큰을 쓰지 않는다. (2.1.358 실측)
    private func claudeModels(_ path: String) async -> ([AgentInfo.Model], [String]) {
        let env = environment
        return await withTaskGroup(of: ([AgentInfo.Model], [String])?.self) { group in
            group.addTask {
                let lines = ProcessRunner.lines(
                    executable: URL(fileURLWithPath: path),
                    arguments: ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                                "--restricted", "--strict-mcp-config", "--no-session-persistence", "--tools", ""],
                    cwd: FileManager.default.temporaryDirectory, environment: env,
                    stdin: #"{"type":"control_request","request_id":"models","request":{"subtype":"initialize"}}"# + "\n")
                do { for try await line in lines { if let found = Self.parseClaudeModels(line) { return found } } } catch {}
                return nil
            }
            group.addTask { try? await Task.sleep(nanoseconds: 20_000_000_000); return nil }
            defer { group.cancelAll() }
            return (await group.next() ?? nil) ?? ([], [])
        }
    }

    static func parseClaudeModels(_ line: String) -> ([AgentInfo.Model], [String])? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              object["type"] as? String == "control_response",
              let response = (object["response"] as? [String: Any])?["response"] as? [String: Any],
              let items = response["models"] as? [[String: Any]] else { return nil }
        var models: [AgentInfo.Model] = []
        var defaults: [String] = []
        for item in items {
            let efforts = item["supportedEffortLevels"] as? [String] ?? []
            if item["value"] as? String == "default" { defaults = efforts; continue }
            // opus 같은 별칭 대신 버전이 고정된 이름을 쓴다.
            guard let id = item["resolvedModel"] as? String ?? item["value"] as? String,
                  !models.contains(where: { $0.id == id }) else { continue }
            models.append(.init(id, item["displayName"] as? String, efforts: efforts))
        }
        return (models, defaults)
    }

    /// "Gemini Neon (High)"처럼 난이도가 이름에 붙은 모델을 하나로 묶는다.
    static func groupVariants(_ models: [AgentInfo.Model]) -> [AgentInfo.Model] {
        var output: [AgentInfo.Model] = []
        for model in models {
            guard let dash = model.id.lastIndex(of: "-"), let open = model.label.lastIndex(of: "(") else { output.append(model); continue }
            let effort = String(model.id[model.id.index(after: dash)...])
            guard AgentInfo.effortOrder.contains(effort), model.label.lowercased().hasSuffix("(\(effort))") else { output.append(model); continue }
            let id = String(model.id[..<dash])
            let label = model.label[..<open].trimmingCharacters(in: .whitespaces)
            if !output.contains(where: { $0.id == id }) { output.append(.init(id, label)) }
            let index = output.firstIndex { $0.id == id }!
            output[index].variants[effort] = model.id
            output[index].efforts = AgentInfo.effortOrder.filter { output[index].variants[$0] != nil }
        }
        return output
    }

    static let ollamaURL = URL(string: "http://127.0.0.1:11434")!

    private func ollamaModels() async -> [AgentInfo.Model]? {
        var request = URLRequest(url: Self.ollamaURL.appendingPathComponent("api/tags"))
        request.timeoutInterval = 2
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Self.parseOllamaTags(data)
    }

    static func parseClaudeLogin(_ text: String) -> Bool? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["loggedIn"] as? Bool
    }

    static func parseTabbedModels(_ text: String) -> [AgentInfo.Model] {
        text.components(separatedBy: "\n").compactMap {
            let parts = $0.components(separatedBy: "\t")
            guard parts.count >= 2, !parts[0].isEmpty, !parts[0].contains(" ") else { return nil }
            return .init(parts[0], parts[1].trimmingCharacters(in: .whitespaces))
        }
    }

    /// 이름에 cloud가 붙은 모델은 Ollama가 외부 서버로 보내므로 뺀다.
    static func parseOllamaTags(_ data: Data) -> [AgentInfo.Model]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = object["models"] as? [[String: Any]] else { return nil }
        return models.compactMap { item in
            guard let name = item["name"] as? String, item["remote_host"] == nil, !name.hasSuffix("cloud") else { return nil }
            return .init(name)
        }
    }
}
