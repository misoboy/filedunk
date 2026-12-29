import AppKit
import FileDunkCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = Store(home: URL(fileURLWithPath: ProcessInfo.processInfo.environment["FILEDUNK_HOME"] ?? NSHomeDirectory() + "/FileDunk"))
    private lazy var center = JobCenter(fallback: store.home.appendingPathComponent("results", isDirectory: true), store: store)
    private lazy var settingsWindow = SettingsWindow(store: store)
    private lazy var jobPanel = JobPanel(center: center)
    private let donut = DonutPanel()
    private let monitor = DragMonitor()
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let folder = ProcessInfo.processInfo.environment["FILEDUNK_DEMO"] {
            Task {
                do { try await Demo(folder: URL(fileURLWithPath: folder), store: store, center: center).run() }
                catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)) }
                NSApp.terminate(nil)
            }
            return
        }
        _ = jobPanel
        store.detect()
        installEditMenu()
        donut.view.actions = { [store] in store.enabledActions }
        donut.view.agentName = { [store] action in
            action?.engine == .redact ? L("AI 없이 처리") : store.destination
        }
        donut.view.onDrop = { [center] action, files in center.add(action, files: files) }
        monitor.onSummon = { [donut, store] in
            store.reloadActions()
            donut.show(at: $0)
        }
        // 드롭 처리가 먼저 끝나도록 조금 기다렸다 닫는다.
        monitor.onRelease = { [donut] in DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { donut.hide() } }
        monitor.start()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "FileDunk")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        runDebugHooks()
        // 메뉴 막대에만 있는 앱이라 처음 켠 사람에게는 설정 창으로 켜졌다는 것과 쓰는 법을 알린다.
        if store.isFirstRun, ProcessInfo.processInfo.environment["FILEDUNK_HOME"] == nil {
            store.finishFirstRun()
            openSettings()
        }
    }

    /// 켜져 있는 앱을 Finder에서 다시 열면 설정 창을 보여 준다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if center.isIdle { return .terminateNow }
        Task {
            await center.shutdown()
            sender.terminate(nil)
        }
        // terminateLater는 메인 큐를 막아 정리 작업이 돌지 못할 수 있다. 취소하고 정리한 뒤 다시 끝낸다.
        return .terminateCancel
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: L("파일을 끌면서 Control을 누르세요"), action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        let agentName = store.defaultAgent?.label ?? L("찾는 중")
        let agentItem = NSMenuItem(title: L("기본 에이전트: \(agentName)"), action: nil, keyEquivalent: "")
        let agentMenu = NSMenu()
        for agent in store.agents where agent.status == .ready {
            let item = agentMenu.addItem(withTitle: agent.kind.label, action: #selector(pickAgent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = agent.kind.rawValue
            item.state = agent.kind == store.defaultAgent ? .on : .off
        }
        agentItem.submenu = agentMenu
        menu.addItem(agentItem)
        menu.addItem(withTitle: L("설정..."), action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: L("FileDunk 정보"), action: #selector(openAbout), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("FileDunk 종료"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func pickAgent(_ sender: NSMenuItem) {
        if let kind = (sender.representedObject as? String).flatMap(AgentKind.init) { store.setDefault(kind) }
    }

    @objc private func openSettings() {
        if settingsWindow.screen.tab == .about { settingsWindow.screen.tab = .agents }
        settingsWindow.show()
    }

    @objc private func openAbout() {
        settingsWindow.screen.tab = .about
        settingsWindow.show()
    }

    /// 메뉴 막대 전용 앱은 편집 메뉴가 없으면 입력 칸에서 복사, 붙여넣기 단축키가 듣지 않는다.
    private func installEditMenu() {
        let edit = NSMenu(title: L("편집"))
        edit.addItem(withTitle: L("실행 취소"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("오려두기"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("복사"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("붙여넣기"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("모두 선택"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: L("창 닫기"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }

    /// 개발용. FILEDUNK_TEST_FILES(쉼표로 구분)와 FILEDUNK_TEST_ACTION으로 드롭을 대신하고, FILEDUNK_SNAPSHOT 접두어로 화면을 저장한다.
    private func runDebugHooks() {
        let env = ProcessInfo.processInfo.environment
        if let tab = env["FILEDUNK_SETTINGS"], let prefix = env["FILEDUNK_SNAPSHOT"] {
            settingsWindow.screen.tab = tab == "actions" ? .actions : tab == "about" ? .about : .agents
            // 사용자의 화면을 가리지 않도록 창을 띄우지 않고 그리기만 한다.
            settingsWindow.screen.fileType = env["FILEDUNK_TYPE"] ?? "txt"
            settingsWindow.screen.draft = (store.actions.first { $0.id == env["FILEDUNK_EDIT"] } ?? store.actions.first).map(Draft.init)
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { if let self, let view = self.settingsWindow.window.contentView { self.save(view, to: "\(prefix)-\(tab).png") } }
            }
        }
        guard let list = env["FILEDUNK_TEST_FILES"] else { return }
        let files = list.split(separator: ",").map { URL(fileURLWithPath: String($0)) }
        if let prefix = env["FILEDUNK_SNAPSHOT"] {
            donut.view.preview(files: files)
            for theme in [NSAppearance.Name.aqua, .darkAqua] {
                donut.view.appearance = NSAppearance(named: theme)
                donut.view.select(at: .zero)
                save(donut.view, to: "\(prefix)-\(theme == .aqua ? "light" : "dark").png")
                donut.view.select(at: NSPoint(x: donut.view.bounds.midX, y: donut.view.bounds.midY + 110))
                save(donut.view, to: "\(prefix)-\(theme == .aqua ? "light" : "dark")-hover.png")
            }
            donut.view.appearance = nil
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { if let self { self.save(self.jobPanel.host, to: prefix + "-jobs.png") } }
            }
        }
        // 작업 도중 종료를 시험한다.
        if let seconds = env["FILEDUNK_TEST_QUIT"].flatMap(Double.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { NSApp.terminate(nil) }
        }
        for id in (env["FILEDUNK_TEST_ACTION"] ?? "").split(separator: ",") {
            if let action = store.actions.first(where: { $0.id == id }) { center.add(action, files: files) }
        }
    }

    private func save(_ view: NSView, to path: String) {
        guard !view.bounds.isEmpty, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
