import Foundation

public struct FileDunkSettings: Codable, Sendable, Equatable {
    /// 비어 있으면 맥의 언어를 따른다.
    public var language: Language?
    /// 비어 있으면 쓸 수 있는 첫 에이전트를 쓴다.
    public var defaultAgent: AgentKind?
    /// 에이전트별 기본 모델. 없으면 그 에이전트의 자체 기본값.
    public var models: [String: String] = [:]
    /// 에이전트별 난이도. 없으면 자동.
    public var efforts: [String: String] = [:]
    /// 도넛에서 끈 지시문과 보여 줄 순서.
    public var disabled: Set<String> = []
    public var order: [String] = []

    /// 사용자가 목록에 더한 확장자.
    public var customExtensions: [String] = []
    /// 종류별로 따로 켜거나 끈 것. 지시문 ID, 확장자 순서.
    public var overrides: [String: [String: Bool]] = [:]

    public init() {}

    public func apply(_ actions: [FileDunkAction]) -> [FileDunkAction] {
        arrange(actions).map { original in
            var action = original
            for (ext, on) in overrides[action.id] ?? [:] {
                if let kind = ActionLibrary.groups[ext] {
                    if on { action.kinds.insert(kind) } else { action.kinds.remove(kind); action.extensions.remove(ext) }
                } else if on {
                    action.extensions.insert(ext)
                    action.excluded.remove(ext)
                } else {
                    action.extensions.remove(ext)
                    action.excluded.insert(ext)
                }
            }
            return action
        }
    }

    /// 한 종류에서만 켜거나 끈다. 큰 종류를 바꿀 때 따로 보이는 확장자까지 같이 바뀌지 않게 지금 상태를 고정한다.
    public mutating func setShown(_ id: String, in type: ActionLibrary.FileType, _ on: Bool, loaded: [FileDunkAction]) {
        guard let before = apply(loaded).first(where: { $0.id == id }) else { return }
        let types = ActionLibrary.fileTypes(apply(loaded), adding: customExtensions)
        overrides[id, default: [:]][type.ext] = on
        guard let after = apply(loaded).first(where: { $0.id == id }) else { return }
        for other in types where other.ext != type.ext && other.shows(before) != other.shows(after) {
            overrides[id, default: [:]][other.ext] = other.shows(before)
        }
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        defaultAgent = (try box.decodeIfPresent(String.self, forKey: .defaultAgent)).flatMap(AgentKind.init)
        language = (try box.decodeIfPresent(String.self, forKey: .language)).flatMap(Language.init)
        models = try box.decodeIfPresent([String: String].self, forKey: .models) ?? [:]
        efforts = try box.decodeIfPresent([String: String].self, forKey: .efforts) ?? [:]
        disabled = try box.decodeIfPresent(Set<String>.self, forKey: .disabled) ?? []
        customExtensions = try box.decodeIfPresent([String].self, forKey: .customExtensions) ?? []
        overrides = try box.decodeIfPresent([String: [String: Bool]].self, forKey: .overrides) ?? [:]
        order = try box.decodeIfPresent([String].self, forKey: .order) ?? []
    }

    public func effectiveDefault(_ agents: [AgentInfo]) -> AgentKind? {
        defaultAgent ?? agents.first { $0.status == .ready && $0.kind.supported }?.kind
    }

    public func arrange(_ actions: [FileDunkAction]) -> [FileDunkAction] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return actions.enumerated().sorted {
            (rank[$0.element.id] ?? Int.max, $0.offset) < (rank[$1.element.id] ?? Int.max, $1.offset)
        }.map(\.element)
    }

    /// 읽지 못하는 파일은 덮어쓰지 않도록 옆으로 옮겨 둔다.
    public static func load(_ url: URL) -> FileDunkSettings {
        guard let data = try? Data(contentsOf: url) else { return FileDunkSettings() }
        if let settings = try? JSONDecoder().decode(FileDunkSettings.self, from: data) { return settings }
        try? FileManager.default.moveItem(at: url, to: JobRunner.freeURL(url.deletingLastPathComponent(), name: "settings.broken.json"))
        return FileDunkSettings()
    }

    public func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
