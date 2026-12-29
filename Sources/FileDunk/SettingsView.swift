import AppKit
import FileDunkCore
import SwiftUI

/// 설정 창의 화면 상태. Command Line Tools에는 @State 매크로가 없어 객체로 둔다.
@MainActor
final class SettingsScreen: ObservableObject {
    enum Tab { case agents, actions, about }
    @Published var tab = Tab.agents
    @Published var draft: Draft?
    /// 고른 파일 종류. nil이면 전체.
    @Published var fileType: String?
    @Published var newExtension = ""
}

struct Draft {
    var id: String
    var isNew: Bool
    var name = ""
    var icon = "sparkles"
    var engine = FileDunkAction.Engine.agent
    var kinds: Set<FileKind> = []
    var extensions = ""
    var several = false
    var minFiles = 1
    var perFile = false
    var sections = ""
    var states: [String] = []
    var prompt = ""

    init() {
        id = "my-" + UUID().uuidString.prefix(8).lowercased()
        isNew = true
        kinds = [.text]
    }

    /// 왼쪽에서 고른 종류로 시작한다.
    mutating func cover(_ type: ActionLibrary.FileType) {
        if let kind = ActionLibrary.groups[type.ext] { self.kinds = [kind] } else { self.kinds = []; extensions = "." + type.ext }
    }

    init(_ action: FileDunkAction) {
        id = action.id; isNew = false; name = action.name; icon = action.icon; engine = action.engine
        kinds = action.kinds; extensions = (action.extensions.sorted().map { "." + $0 } + action.excluded.sorted().map { "!." + $0 }).joined(separator: ", ")
        minFiles = action.minFiles; several = action.minFiles > 1
        prompt = action.prompt; perFile = action.perFile
        sections = action.sections.joined(separator: ", "); states = action.states
    }

    var action: FileDunkAction {
        let words = extensions.lowercased().split { ", \n\t".contains($0) }
        let clean = { (list: [Substring]) in Set(list.map { String($0.drop { "!.".contains($0) }) }.filter { !$0.isEmpty }) }
        let items = clean(words.filter { !$0.hasPrefix("!") })
        var action = FileDunkAction(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), icon: icon, engine: engine,
                          kinds: kinds, extensions: items, minFiles: several ? max(2, minFiles) : 1,
                          prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines))
        action.perFile = perFile && !several && engine == .agent
        action.excluded = clean(words.filter { $0.hasPrefix("!") })
        if engine == .agent {
            action.sections = sections.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            action.states = states
        }
        return action
    }
}

struct SettingsView: View {
    @ObservedObject var store: Store
    @ObservedObject var screen: SettingsScreen

    private let icons = ["sparkles", "text.alignleft", "stethoscope", "globe", "checklist", "tablecells", "text.viewfinder",
                         "chevron.left.forwardslash.chevron.right", "gearshape.2", "arrow.left.arrow.right", "eye.slash",
                         "magnifyingglass", "lightbulb", "envelope", "calendar", "doc.text", "chart.bar", "hammer",
                         "shield", "pencil", "tag", "person", "book", "star"]

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $screen.tab) {
                Text(L("에이전트")).tag(SettingsScreen.Tab.agents)
                Text(L("지시문")).tag(SettingsScreen.Tab.actions)
                Text(L("정보")).tag(SettingsScreen.Tab.about)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 330).padding(12)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                // 다른 언어로 바꿔 놓고도 찾을 수 있게 지구본으로 표시한다.
                Picker(selection: Binding(get: { store.settings.language }, set: {
                    store.setLanguage($0)
                    // 편집 중이던 내장 지시문이 앞 언어로 저장되지 않게 닫는다.
                    screen.draft = nil
                    NSApp.keyWindow?.title = L("FileDunk 설정")
                })) {
                    Text(L("자동")).tag(Language?.none)
                    ForEach(Language.allCases, id: \.self) { Text($0.label).tag(Language?.some($0)) }
                } label: { Image(systemName: "globe") }
                    .frame(width: 130).padding(.trailing, 14).accessibilityLabel(L("언어"))
            }
            Divider()
            switch screen.tab {
            case .agents: agentTab
            case .actions: actionTab
            case .about: aboutTab
            }
        }
        .frame(width: 940, height: 600)
        .alert(L("확인해 주세요"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button(L("확인")) {}
        } message: { Text(store.error ?? "") }
    }

    // MARK: 에이전트

    private var agentTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("메뉴 막대에 있어요. Finder에서 파일을 끌면서 Control을 누르고 조각에 놓으세요.")).fontWeight(.medium)
            HStack {
                Text(L("기본 에이전트를 고르세요. 모든 지시문이 이 에이전트로 파일을 보내요.")).foregroundStyle(.secondary)
                Spacer()
                if store.detecting { ProgressView().controlSize(.small) }
                Button(L("다시 찾기")) { store.detect() }.disabled(store.detecting)
            }
            ScrollView {
                VStack(spacing: 8) { ForEach(store.agents) { agentRow($0) } }
            }
        }.padding(16)
    }

    private func agentRow(_ agent: AgentInfo) -> some View {
        let ready = agent.status == .ready
        let chosen = store.defaultAgent == agent.kind
        return HStack(spacing: 12) {
            Button { store.setDefault(agent.kind) } label: {
                Image(systemName: chosen ? "largecircle.fill.circle" : "circle").font(.system(size: 16))
                    .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain).disabled(!ready).accessibilityLabel(L("\(agent.kind.label)를 기본으로"))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(agent.kind.label).fontWeight(.semibold)
                    if chosen { Text(L("기본")).font(.caption2).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.2))) }
                    Text(agent.statusLabel).font(.caption).foregroundStyle(ready ? Color.green : Color.secondary)
                    if let version = agent.version { Text(version).font(.caption).foregroundStyle(.tertiary).lineLimit(1) }
                }
                Text(agent.kind.note).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if ready {
                VStack(alignment: .trailing, spacing: 6) {
                    modelPicker(agent)
                    effortSlider(agent)
                }.frame(width: 270)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(chosen ? 0.07 : 0.03)))
        .opacity(ready ? 1 : 0.65)
    }

    private func modelPicker(_ agent: AgentInfo) -> some View {
        let value = store.settings.models[agent.kind.rawValue]
        return Picker(L("모델"), selection: Binding(get: { value ?? "" }, set: { store.setModel($0.isEmpty ? nil : $0, for: agent.kind) })) {
            Text(agent.kind == .ollama ? L("첫 번째 모델") : L("도구 기본값")).tag("")
            ForEach(agent.models) { Text($0.label).tag($0.id) }
            // 목록에서 사라진 모델도 무엇을 골랐는지 보이게 한다.
            if let value, !agent.models.contains(where: { $0.id == value }) { Text(value).tag(value) }
        }
    }

    /// 맨 왼쪽은 자동. 오른쪽으로 갈수록 오래 생각한다.
    @ViewBuilder private func effortSlider(_ agent: AgentInfo) -> some View {
        let efforts = agent.efforts(for: store.settings.models[agent.kind.rawValue])
        if !efforts.isEmpty {
            let current = store.settings.efforts[agent.kind.rawValue].flatMap { efforts.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            HStack(spacing: 8) {
                Text(L("난이도"))
                Slider(value: Binding(get: { Double(current) }, set: {
                    let index = Int($0.rounded())
                    if index != current { store.setEffort(index == 0 ? nil : efforts[index - 1], for: agent.kind) }
                }), in: 0...Double(efforts.count), step: 1)
                Text(current == 0 ? L("자동") : AgentInfo.effortLabel(efforts[current - 1])).font(.caption).frame(width: 52, alignment: .leading)
            }
        }
    }

    // MARK: 정보

    private var aboutTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("FileDunk").font(.title2).bold()
                        Text(L("버전 \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                card(L("FileDunk의 약속")) {
                    ForEach(Array(Notices.promises.enumerated()), id: \.offset) { index, text in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(index + 1)").fontWeight(.semibold).foregroundStyle(Color.accentColor)
                            Text(text)
                        }
                    }
                }
                card(L("파일이 어디로 가나요")) {
                    ForEach(Notices.dataFlow, id: \.name) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Text(item.name).fontWeight(.medium).frame(width: 150, alignment: .leading)
                            Text(item.text).foregroundStyle(.secondary)
                        }
                    }
                }
                card(L("라이선스")) {
                    Text(Notices.license)
                    Text(Notices.warranty).foregroundStyle(.secondary)
                    if let file = Bundle.main.url(forResource: "LICENSE", withExtension: "txt") {
                        Button(L("전문 보기")) { NSWorkspace.shared.open(file) }
                    }
                }
                card(L("고지")) {
                    Text(Notices.hancom)
                    Text(Notices.affiliation).foregroundStyle(.secondary)
                }
            }
            .textSelection(.enabled).padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func card(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    // MARK: 지시문

    private var fileTypes: [ActionLibrary.FileType] { store.fileTypes }
    /// 네 가지 큰 종류를 먼저, 확장자는 많이 찬 것부터.
    private var rankedTypes: [(ActionLibrary.FileType, Int)] {
        let enabled = store.enabledActions
        let counted = fileTypes.map { type in (type, enabled.filter(type.shows).count) }
        return Array(counted.prefix(4)) + counted.dropFirst(4).sorted { ($1.1, $0.0.ext) < ($0.1, $1.0.ext) }
    }
    private var currentType: ActionLibrary.FileType? { fileTypes.first { $0.ext == screen.fileType } }
    /// 종류를 골랐으면 그 종류에 뜨는 것을 위로 모은다.
    private var visibleActions: [FileDunkAction] {
        guard let type = currentType else { return store.actions }
        return store.actions.filter { isOn($0, type) } + store.actions.filter { !isOn($0, type) }
    }
    private func isOn(_ action: FileDunkAction, _ type: ActionLibrary.FileType?) -> Bool {
        !store.settings.disabled.contains(action.id) && (type?.shows(action) ?? true)
    }

    private var actionTab: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L("파일 종류별 사용 개수")).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 10)
                ScrollView {
                    VStack(spacing: 1) {
                        typeRow(L("전체 보기"), nil, nil)
                        ForEach(rankedTypes, id: \.0.ext) { type, count in typeRow(type.label, type.ext, count) }
                    }.padding(8)
                }
                Divider()
                HStack(spacing: 6) {
                    TextField(".vue", text: $screen.newExtension).textFieldStyle(.roundedBorder).onSubmit(addExtension)
                    Button(L("+ 확장자"), action: addExtension).disabled(screen.newExtension.isEmpty)
                }.padding(10)
            }.frame(width: 180)
            Divider()
            VStack(spacing: 0) {
                Text(currentType.map { L("\($0.label)에 띄울 지시문을 체크하세요") } ?? L("체크를 끄면 모든 종류에서 숨겨요"))
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.top, 10)
                ScrollView {
                    VStack(spacing: 2) { ForEach(visibleActions) { actionRow($0) } }.padding(8)
                }
                ForEach(store.problems, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange).padding(.horizontal, 8) }
                Divider()
                HStack {
                    Button {
                        var draft = Draft()
                        if let type = currentType { draft.cover(type) }
                        screen.draft = draft
                    } label: { Label(L("새 지시문"), systemImage: "plus") }
                    Spacer()
                    Button {
                        try? FileManager.default.createDirectory(at: store.actionFolder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(store.actionFolder)
                    } label: { Image(systemName: "folder") }
                        .buttonStyle(.plain).help(L("지시문 파일 보기. 백업하거나 다른 사람과 나눌 때 써요."))
                }.padding(10)
            }.frame(width: 280)
            Divider()
            if screen.draft != nil { editor } else {
                Text(L("지시문을 고르거나 새로 만드세요.")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func addExtension() {
        guard let ext = store.addExtension(screen.newExtension) else { return }
        screen.newExtension = ""
        screen.fileType = ext
    }

    private func typeRow(_ label: String, _ ext: String?, _ count: Int?) -> some View {
        Button { screen.fileType = ext } label: {
            HStack {
                Text(label).lineLimit(1)
                Spacer(minLength: 4)
                if let ext, screen.fileType == ext, store.settings.customExtensions.contains(ext) {
                    Button {
                        store.removeExtension(ext)
                        screen.fileType = nil
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help(L("추가한 확장자 지우기"))
                }
                if let count { countText(count) }
            }
            .padding(.horizontal, 8).padding(.vertical, 4).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 6).fill(screen.fileType == ext ? Color.accentColor.opacity(0.2) : .clear))
        }.buttonStyle(.plain)
    }

    private func countText(_ count: Int) -> some View {
        let limit = ActionLibrary.maxSlices
        return Text("\(count)/\(limit)").font(.caption).monospacedDigit()
            .foregroundStyle(count > limit ? Color.red : count == limit ? Color.orange : Color.secondary)
    }

    /// 지금 편집 중인 내용을 저장하면 종류별로 몇 개가 되는지. 많이 찬 것부터 보여 준다.
    private func usage(_ draft: Draft) -> [(String, Int)] {
        let action = draft.action
        let others = store.enabledActions.filter { $0.id != action.id }
        let counts = ActionLibrary.fileTypes(others + [action]).filter { $0.shows(action) }
            .map { type in (type.label, (others + [action]).filter(type.shows).count) }
        return Array(counts.sorted { $0.1 > $1.1 }.prefix(5))
    }

    private func actionRow(_ action: FileDunkAction) -> some View {
        let type = currentType
        let enabled = isOn(action, type)
        let hidden = type != nil && store.settings.disabled.contains(action.id)
        // 비밀값 가리기는 글자 파일만 다룬다.
        let unfit = type.map { action.engine == .redact && FileKind.of(URL(fileURLWithPath: "/x.\($0.ext)")) != .text } ?? false
        let selected = screen.draft?.id == action.id
        // 순서는 도넛에 뜨는 것끼리만 바꾼다.
        let shown = type == nil ? store.actions : visibleActions.filter { isOn($0, type) }
        let index = shown.firstIndex { $0.id == action.id }
        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { enabled }, set: {
                if let type { store.setShown(action, in: type, $0) } else { store.setEnabled(action.id, $0) }
            })).labelsHidden().toggleStyle(.checkbox).disabled(hidden || unfit)
            Button { screen.draft = Draft(action) } label: {
                HStack(spacing: 8) {
                    Image(systemName: action.icon).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(action.name).lineLimit(1)
                        Text(hidden ? L("전체 보기에서 꺼 둠") : summary(action)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).opacity(enabled ? 1 : 0.45)
            Button { if let index { store.swap(action.id, shown[index - 1].id) } } label: { Image(systemName: "chevron.up") }.buttonStyle(.plain).disabled(index == nil || index == 0).help(L("위로"))
            Button { if let index { store.swap(action.id, shown[index + 1].id) } } label: { Image(systemName: "chevron.down") }.buttonStyle(.plain).disabled((index ?? shown.count) + 1 >= shown.count).help(L("아래로"))
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Color.accentColor.opacity(0.2) : .clear))
    }

    private func summary(_ action: FileDunkAction) -> String {
        (kindNames.filter { action.kinds.contains($0.0) }.map(\.1) + action.extensions.sorted().map { "." + $0 }).joined(separator: ", ")
    }

    private var kindNames: [(FileKind, String)] { [(.text, L("모든 텍스트")), (.document, L("문서")), (.pdf, "PDF"), (.image, L("이미지"))] }

    private var draft: Binding<Draft> { Binding(get: { screen.draft ?? Draft() }, set: { screen.draft = $0 }) }

    private var editor: some View {
        let value = draft.wrappedValue
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Menu {
                    ForEach(icons, id: \.self) { name in Button { draft.wrappedValue.icon = name } label: { Image(systemName: name) } }
                } label: { Image(systemName: value.icon) }.frame(width: 60)
                TextField(L("이름 (예: 회의록 정리)"), text: draft.name).textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("이 파일에서 보여 주기")).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    ForEach(kindNames, id: \.0) { kind, name in
                        Toggle(name, isOn: Binding(get: { value.kinds.contains(kind) }, set: {
                            if $0 { draft.wrappedValue.kinds.insert(kind) } else { draft.wrappedValue.kinds.remove(kind) }
                        })).disabled(value.engine == .redact && kind != .text)
                    }
                }
                TextField(L("확장자 추가 (예: .log, .csv)"), text: draft.extensions).textFieldStyle(.roundedBorder)
                Toggle(L("파일을 2개 이상 놓았을 때만"), isOn: draft.several)
                HStack(spacing: 10) {
                    Text(L("저장하면")).font(.caption).foregroundStyle(.secondary)
                    ForEach(usage(value), id: \.0) { item in
                        HStack(spacing: 3) { Text(item.0).font(.caption); countText(item.1) }
                    }
                }
            }
            if value.engine == .agent {
                Picker(L("여러 파일을 놓으면"), selection: Binding(get: { value.perFile && !value.several }, set: { draft.wrappedValue.perFile = $0 })) {
                    Text(L("한꺼번에 처리해 결과 1개")).tag(false)
                    Text(L("파일마다 따로 처리해 결과 여러 개")).tag(true)
                }.disabled(value.several)
                Text(L("결과에 꼭 들어갈 제목, 순서대로")).font(.caption).foregroundStyle(.secondary)
                TextField(L("비워 두면 정하지 않아요 (예: 결론, 근거, 할 일)"), text: draft.sections).textFieldStyle(.roundedBorder)
                Text(L("지시 내용")).font(.caption).foregroundStyle(.secondary)
                TextEditor(text: draft.prompt).font(.system(size: 13)).padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
            } else {
                Text(L("AI 없이 이 컴퓨터 안에서 규칙으로 가려요. 지시문은 바꿀 수 없어요.")).foregroundStyle(.secondary)
                Spacer()
            }
            HStack {
                if !value.isNew && store.isChanged(value.id) {
                    Button(store.isBuiltIn(value.id) ? L("기본값으로") : L("삭제"), role: .destructive) {
                        store.removeFile(value.id)
                        screen.draft = store.actions.first { $0.id == value.id }.map(Draft.init)
                    }
                }
                Spacer()
                Button(L("취소")) { screen.draft = nil }
                Button(L("저장")) {
                    if store.save(value.action) { screen.draft = store.actions.first { $0.id == value.id }.map(Draft.init) }
                }.keyboardShortcut("s", modifiers: .command).buttonStyle(.borderedProminent)
            }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

@MainActor
final class SettingsWindow {
    let window: NSWindow
    let screen = SettingsScreen()
    private let store: Store

    init(store: Store) {
        self.store = store
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 600), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("FileDunk 설정")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(store: store, screen: screen))
        window.center()
    }

    func show() {
        store.detect()
        store.reloadActions()
        window.title = L("FileDunk 설정")
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
