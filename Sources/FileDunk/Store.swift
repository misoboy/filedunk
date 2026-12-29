import AppKit
import FileDunkCore

/// 설정, 감지한 에이전트, 지시문을 한곳에 모은다.
@MainActor
final class Store: ObservableObject {
    let home: URL
    var actionFolder: URL { home.appendingPathComponent("actions", isDirectory: true) }
    private var settingsFile: URL { home.appendingPathComponent("settings.json") }

    @Published private(set) var settings: FileDunkSettings
    @Published private(set) var agents: [AgentInfo] = []
    @Published private(set) var detecting = false
    @Published private(set) var actions: [FileDunkAction] = []
    /// 종류별로 켜고 끈 것을 반영하기 전의 지시문.
    private var loaded: [FileDunkAction] = []
    @Published private(set) var problems: [String] = []
    @Published var error: String?
    private var detection: Task<[AgentInfo], Never>?

    init(home: URL) {
        self.home = home
        settings = FileDunkSettings.load(home.appendingPathComponent("settings.json"))
        Localizer.language = Localizer.resolve(settings.language)
        reloadActions()
    }

    var isFirstRun: Bool { !FileManager.default.fileExists(atPath: settingsFile.path) }
    func finishFirstRun() { change { _ in } }

    var enabledActions: [FileDunkAction] { actions.filter { !settings.disabled.contains($0.id) } }
    var defaultAgent: AgentKind? { settings.effectiveDefault(agents) }

    func setLanguage(_ language: Language?) {
        Localizer.language = Localizer.resolve(language)
        change { $0.language = language }
        reloadActions()
    }

    // MARK: 에이전트

    func detect() {
        guard detection == nil else { return }
        detecting = true
        let task = Task { await AgentDetector.make().detectAll() }
        detection = task
        Task {
            agents = await task.value
            detecting = false
            detection = nil
        }
    }

    /// 앱을 켜자마자 놓은 파일도 감지가 끝난 뒤 처리한다.
    func choice(for action: FileDunkAction) async throws -> AgentChoice? {
        guard action.engine == .agent else { return nil }
        if let detection { agents = await detection.value }
        return try AgentChoice.resolve(settings: settings, agents: agents)
    }

    func setDefault(_ kind: AgentKind) { change { $0.defaultAgent = kind } }
    func setModel(_ model: String?, for kind: AgentKind) { change { $0.models[kind.rawValue] = model } }
    func setEffort(_ effort: String?, for kind: AgentKind) { change { $0.efforts[kind.rawValue] = effort } }

    /// 도넛 가운데에 보일 이름. 예: Claude Sonnet 5.6
    var destination: String? {
        guard let kind = defaultAgent else { return nil }
        guard let id = settings.models[kind.rawValue],
              let model = agents.first(where: { $0.kind == kind })?.models.first(where: { $0.id == id }) else { return kind.label }
        return model.label
    }

    // MARK: 지시문

    func reloadActions() {
        let result = ActionLibrary.load(userFolder: actionFolder)
        loaded = result.actions
        actions = settings.apply(loaded)
        problems = result.problems
    }

    func setEnabled(_ id: String, _ enabled: Bool) {
        if enabled, let action = actions.first(where: { $0.id == id }), let message = limitMessage(enabledActions + [action]) {
            error = message
            return
        }
        change { if enabled { $0.disabled.remove(id) } else { $0.disabled.insert(id) } }
    }

    /// 화면에 보이는 목록에서 바로 옆 지시문과 자리를 바꾼다.
    func swap(_ id: String, _ other: String) {
        var ids = actions.map(\.id)
        guard let a = ids.firstIndex(of: id), let b = ids.firstIndex(of: other) else { return }
        ids.swapAt(a, b)
        change { $0.order = ids }
    }

    var fileTypes: [ActionLibrary.FileType] { ActionLibrary.fileTypes(actions, adding: settings.customExtensions) }

    func setShown(_ action: FileDunkAction, in type: ActionLibrary.FileType, _ on: Bool) {
        var next = settings
        next.setShown(action.id, in: type, on, loaded: loaded)
        if on, let message = limitMessage(next.apply(loaded).filter { !next.disabled.contains($0.id) }) {
            error = message
            return
        }
        change { $0 = next }
    }

    /// 목록에 확장자를 더하고 고를 수 있는 이름을 돌려준다. 이미 있으면 그것을 고른다.
    func addExtension(_ text: String) -> String? {
        do {
            let ext = try ActionLibrary.cleanExtension(text)
            if !fileTypes.contains(where: { $0.ext == ext }) { change { $0.customExtensions.append(ext) } }
            return ext
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func removeExtension(_ ext: String) {
        change { settings in
            settings.customExtensions.removeAll { $0 == ext }
            for id in settings.overrides.keys { settings.overrides[id]?[ext] = nil }
        }
    }

    func isBuiltIn(_ id: String) -> Bool { ActionLibrary.builtIn.contains { $0.id == id } }
    private func hasFile(_ id: String) -> Bool { FileManager.default.fileExists(atPath: file(id).path) }
    func isChanged(_ id: String) -> Bool { hasFile(id) || settings.overrides[id]?.isEmpty == false }
    private func file(_ id: String) -> URL { actionFolder.appendingPathComponent(id + ".md") }

    func save(_ action: FileDunkAction) -> Bool {
        do {
            // 저장한 그대로 다시 읽히는지 먼저 본다.
            let checked = try FileDunkAction.parse(action.source, id: action.id)
            if !settings.disabled.contains(action.id),
               let message = limitMessage(enabledActions.filter { $0.id != action.id } + [checked]) { throw FileDunkError(message) }
            try FileManager.default.createDirectory(at: actionFolder, withIntermediateDirectories: true)
            try action.source.write(to: file(action.id), atomically: true, encoding: .utf8)
            // 편집 화면에는 종류별 설정까지 반영된 모습이 보였으므로 이제 파일이 기준이다.
            change { $0.overrides[action.id] = nil }
            reloadActions()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// 내장 지시문은 기본값으로 돌아가고, 직접 만든 지시문은 없어진다. 파일은 휴지통으로 간다.
    func removeFile(_ id: String) {
        do { if hasFile(id) { try FileManager.default.trashItem(at: file(id), resultingItemURL: nil) } }
        catch {
            self.error = error.localizedDescription
            return
        }
        change { $0.overrides[id] = nil }
        reloadActions()
    }

    private func limitMessage(_ actions: [FileDunkAction]) -> String? {
        let over = ActionLibrary.overLimit(actions)
        let names = over.joined(separator: ", ")
        return over.isEmpty ? nil : L("한 파일 종류에 최대 \(ActionLibrary.maxSlices)개까지 켤 수 있어요. 넘는 종류: \(names)")
    }

    private func change(_ edit: (inout FileDunkSettings) -> Void) {
        var next = settings
        edit(&next)
        do {
            try next.save(settingsFile)
            settings = next
            actions = settings.apply(loaded)
        } catch { self.error = L("설정을 저장하지 못했습니다: \(error.localizedDescription)") }
    }
}
