import AppKit
import FileDunkCore
import SwiftUI

@MainActor
final class JobCenter: ObservableObject {
    struct Job: Identifiable {
        enum State { case waiting, running, done, failed }
        let id = UUID()
        let action: FileDunkAction
        let files: [URL]
        var state = State.waiting
        var status = L("차례 기다리는 중")
        var results: [URL] = []
        var issue: String?
        var started = Date()
        var title: String {
            files.count > 1 ? L("\(files[0].lastPathComponent) 외 \(files.count - 1)개") : files[0].lastPathComponent
        }
    }

    @Published private(set) var jobs: [Job] = []
    var onChange: (() -> Void)?
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private let limit = 2
    private let fallback: URL

    private let store: Store

    init(fallback: URL, store: Store) {
        self.fallback = fallback
        self.store = store
    }

    func add(_ action: FileDunkAction, files: [URL]) {
        guard !files.isEmpty else { return }
        // 이전 결과는 뒤로 보내 제목이 원본을 따르게 한다.
        let earlier = action.previous(in: files)
        jobs.insert(Job(action: action, files: files.filter { !earlier.contains($0) } + earlier), at: 0)
        pump()
    }

    /// 돌고 있으면 멈추고, 목록에서 지운다. 만들어진 결과 파일은 그대로 둔다.
    func remove(_ id: UUID) {
        tasks.removeValue(forKey: id)?.cancel()
        jobs.removeAll { $0.id == id }
        pump()
    }

    var isIdle: Bool { tasks.isEmpty }

    /// 앱을 끝낼 때 쓴다. 에이전트를 멈추고 임시 사본을 치울 때까지 최대 3초 기다린다.
    func shutdown() async {
        let running = Array(tasks.values)
        jobs.removeAll()
        running.forEach { $0.cancel() }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for task in running { await task.value } }
            group.addTask { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            await group.next()
            group.cancelAll()
        }
        tasks.removeAll()
    }

    private func update(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
    }

    private func pump() {
        while jobs.filter({ $0.state == .running }).count < limit,
              let job = jobs.last(where: { $0.state == .waiting }) {
            update(job.id) { $0.state = .running; $0.status = L("시작하는 중"); $0.started = Date() }
            tasks[job.id] = Task { [weak self, fallback, store] in
                do {
                    let choice = try await store.choice(for: job.action)
                    let prefix = choice.map { $0.agent.kind.label + ", " } ?? ""
                    let result = try await JobRunner.run(job.action, files: job.files, choice: choice, fallback: fallback) { text in
                        Task { @MainActor in self?.update(job.id) { if $0.state == .running { $0.status = prefix + text } } }
                    }
                    self?.update(job.id) { $0.state = .done; $0.status = result.note; $0.results = result.files; $0.issue = result.issue }
                } catch {
                    self?.update(job.id) { $0.state = .failed; $0.status = error.localizedDescription }
                }
                self?.tasks[job.id] = nil
                self?.pump()
            }
        }
        onChange?()
    }
}

struct JobListView: View {
    @ObservedObject var center: JobCenter

    var body: some View {
        VStack(spacing: 8) {
            ForEach(center.jobs.prefix(5)) { job in row(job) }
        }
        .padding(10)
        .frame(width: 340)
        .fixedSize()
    }

    private func row(_ job: JobCenter.Job) -> some View {
        HStack(spacing: 10) {
            Group {
                switch job.state {
                case .waiting, .running: ProgressView().controlSize(.small)
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(job.action.name): \(job.title)").font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(job.status).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    if job.state == .running { Text(job.started, style: .timer).monospacedDigit() }
                }.font(.system(size: 11)).foregroundStyle(.secondary)
                if let issue = job.issue {
                    Text(issue).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if let first = job.results.first {
                Button(L("열기")) { NSWorkspace.shared.open(first) }.controlSize(.small)
                Button { NSWorkspace.shared.activateFileViewerSelecting(job.results) } label: { Image(systemName: "folder") }
                    .buttonStyle(.plain).help(L("Finder에서 보기"))
            }
            Button { center.remove(job.id) } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(job.state == .running ? L("멈추기") : L("목록에서 지우기"))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.12)))
    }
}

/// 오른쪽 위에 뜨는 진행 패널. 누르지 않는 한 쓰던 앱의 초점을 뺏지 않는다.
@MainActor
final class JobPanel {
    let host: NSHostingView<JobListView>
    private let panel: NSPanel
    private let center: JobCenter

    init(center: JobCenter) {
        self.center = center
        host = NSHostingView(rootView: JobListView(center: center))
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = host
        center.onChange = { [weak self] in DispatchQueue.main.async { self?.layout() } }
    }

    private func layout() {
        guard !center.jobs.isEmpty else { return panel.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        guard let area = (panel.isVisible ? panel.screen : nil)?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        panel.setFrame(NSRect(x: area.maxX - size.width - 8, y: area.maxY - size.height - 8, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}
