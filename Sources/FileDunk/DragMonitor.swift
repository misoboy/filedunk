import AppKit

/// 다른 앱에서 시작한 파일 드래그를 지켜보다가, 드래그 중 Control을 누르는 순간 알린다.
/// 마우스 이벤트만 보므로 손쉬운 사용 권한이 필요 없다.
@MainActor
final class DragMonitor {
    var onSummon: ((NSPoint) -> Void)?
    var onRelease: (() -> Void)?

    private let pasteboard = NSPasteboard(name: .drag)
    private var baseline = 0
    private var wasHeld = false
    private var timer: Timer?
    private var monitors: [Any] = []

    func start() {
        baseline = pasteboard.changeCount
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.begin() }
        }) { monitors.append(monitor) }
    }

    private func begin() {
        baseline = pasteboard.changeCount
        wasHeld = false
        timer?.invalidate()
        // 버튼을 누르고 있는 동안에만 돈다.
        let timer = Timer(timeInterval: 1.0 / 40, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard NSEvent.pressedMouseButtons & 1 == 1 else {
            timer?.invalidate()
            timer = nil
            onRelease?()
            return
        }
        guard pasteboard.changeCount != baseline, pasteboard.types?.contains(.fileURL) == true else { return }
        let held = NSEvent.modifierFlags.contains(.control)
        if held && !wasHeld { onSummon?(NSEvent.mouseLocation) }
        wasHeld = held
    }
}
