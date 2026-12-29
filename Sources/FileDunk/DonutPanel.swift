import AppKit
import FileDunkCore

@MainActor
final class DonutPanel {
    let view = DonutView(frame: NSRect(x: 0, y: 0, width: 372, height: 372))
    private let panel: NSPanel

    init() {
        panel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = view
        view.onExit = { [weak self] in self?.hide() }
    }

    /// 가운데 구멍이 커서 밑에 온다. 그대로 놓으면 취소다.
    func show(at point: NSPoint) {
        view.reset()
        let size = view.frame.size
        panel.setFrameOrigin(NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

@MainActor
final class DonutView: NSView {
    var actions: () -> [FileDunkAction] = { [] }
    var agentName: (FileDunkAction?) -> String? = { _ in nil }
    var onDrop: ((FileDunkAction, [URL]) -> Void)?
    var onExit: (() -> Void)?

    private let geometry = DonutGeometry(inner: 64, outer: 164)
    private var files: [URL] = []
    private var slices: [FileDunkAction] = []
    private var selected: Int?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { nil }

    func reset() {
        files = []
        slices = []
        selected = nil
        needsDisplay = true
    }

    // MARK: 드롭 받기

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        preview(files: objects as? [URL] ?? [])
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        select(at: convert(sender.draggingLocation, from: nil))
        guard selected != nil else { return [] }
        // Control을 누르고 있으면 링크만 허용되는 식으로 허용 동작이 달라진다. 원본을 옮기는 동작은 받지 않는다.
        let mask = sender.draggingSourceOperationMask
        return [.copy, .link, .generic].first { mask.contains($0) } ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onExit?() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        select(at: convert(sender.draggingLocation, from: nil))
        guard let selected else { return false }
        let action = slices[selected]
        let dropped = files
        // 드래그를 보낸 앱이 기다리지 않게 바로 돌려준다.
        DispatchQueue.main.async { [weak self] in self?.onDrop?(action, dropped) }
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { onExit?() }

    func preview(files: [URL]) {
        self.files = files
        slices = ActionLibrary.matching(files, in: actions())
        needsDisplay = true
    }

    func select(at point: NSPoint) {
        let next = geometry.slice(dx: point.x - bounds.midX, dy: point.y - bounds.midY, count: slices.count)
        if next != selected {
            selected = next
            needsDisplay = true
        }
    }

    // MARK: 그리기

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    override func draw(_ dirtyRect: NSRect) {
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let surface = isDark ? NSColor(white: 0.17, alpha: 0.97) : NSColor(white: 1, alpha: 0.97)
        let ink = isDark ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.1, alpha: 1)
        let quiet = ink.withAlphaComponent(0.6)

        // 완전히 투명한 곳은 드래그가 뒤 창으로 빠져나가므로 아주 옅게 칠한다.
        NSColor.black.withAlphaComponent(0.02).setFill()
        NSBezierPath(ovalIn: bounds).fill()

        let count = max(slices.count, 1)
        for index in 0..<count {
            let active = selected == index && index < slices.count
            fill(slicePath(index, count: count, center: center, grow: active ? 6 : 0), active ? .controlAccentColor : surface)
            guard index < slices.count else { continue }
            let angle = DonutGeometry.midAngle(index, count: count)
            let radius = (geometry.inner + geometry.outer) / 2 + 2
            let spot = NSPoint(x: center.x + sin(angle) * radius, y: center.y + cos(angle) * radius)
            let color = active ? NSColor.white : ink
            drawIcon(slices[index].icon, at: NSPoint(x: spot.x, y: spot.y + 11), color: color)
            // 조각이 많을수록 폭이 좁아진다. 두 줄까지 쓴다.
            let width = min(88, 2 * radius * sin(.pi / Double(max(count, 3))) - 14)
            drawText(slices[index].name, at: NSPoint(x: spot.x, y: spot.y - 16), size: count > 5 ? 11.5 : 13,
                     weight: .semibold, width: width, color: color, lines: 2)
        }

        fill(CGPath(ellipseIn: CGRect(x: center.x - 55, y: center.y - 55, width: 110, height: 110), transform: nil), surface)
        guard !files.isEmpty else { return }
        if slices.isEmpty {
            drawText(L("맞는 작업이 없어요"), at: center, size: 12, weight: .medium, width: 92, color: ink, lines: 2)
        } else if let selected {
            drawText(slices[selected].name, at: NSPoint(x: center.x, y: center.y + 9), size: 13.5, weight: .bold, width: 96, color: ink)
            drawText(agentName(slices[selected]) ?? L("에이전트 찾는 중"), at: NSPoint(x: center.x, y: center.y - 11), size: 10.5, weight: .regular, width: 92, color: quiet)
        } else {
            drawText(fileLabel, at: NSPoint(x: center.x, y: center.y + 9), size: 14, weight: .bold, width: 96, color: ink)
            drawText(L("여기 놓으면 취소"), at: NSPoint(x: center.x, y: center.y - 11), size: 10.5, weight: .regular, width: 96, color: quiet)
        }
    }

    private var fileLabel: String {
        let types = Set(files.map { $0.pathExtension.uppercased() })
        let type = types.count == 1 ? types.first! : ""
        let name = type.isEmpty || type.count > 5 ? L("파일") : type
        return L("\(name) \(files.count)개")
    }

    private func fill(_ path: CGPath, _ color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 8, color: NSColor.black.withAlphaComponent(isDark ? 0.5 : 0.22).cgColor)
        context.setFillColor(color.cgColor)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
        context.addPath(path)
        context.setStrokeColor((isDark ? NSColor.white : .black).withAlphaComponent(0.1).cgColor)
        context.setLineWidth(0.75)
        context.strokePath()
    }

    /// 조각 사이가 안팎으로 같은 폭만큼 떨어지고 모서리가 둥근 모양.
    private func slicePath(_ index: Int, count: Int, center: NSPoint, grow: Double) -> CGPath {
        let corner = 9.0
        let gap = 5.0
        let inner = geometry.inner + corner
        let outer = geometry.outer + grow - corner
        let path = CGMutablePath()
        if count == 1 {
            path.addArc(center: center, radius: (inner + outer) / 2, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            path.closeSubpath()
            return path.copy(strokingWithWidth: outer - inner + 2 * corner, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }
        let middle = .pi / 2 - DonutGeometry.midAngle(index, count: count)
        let half = .pi / Double(count)
        let outerHalf = half - asin((gap / 2 + corner) / outer)
        let innerHalf = half - asin((gap / 2 + corner) / inner)
        path.addArc(center: center, radius: outer, startAngle: middle - outerHalf, endAngle: middle + outerHalf, clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: middle + innerHalf, endAngle: middle - innerHalf, clockwise: true)
        path.closeSubpath()
        return path.union(path.copy(strokingWithWidth: corner * 2, lineCap: .round, lineJoin: .round, miterLimit: 1))
    }

    private func drawIcon(_ name: String, at point: NSPoint, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: 19, weight: .medium).applying(.init(paletteColors: [color]))
        guard let image = (NSImage(systemSymbolName: name, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil))?.withSymbolConfiguration(config) else { return }
        image.draw(in: NSRect(x: point.x - image.size.width / 2, y: point.y - image.size.height / 2,
                              width: image.size.width, height: image.size.height))
    }

    private func drawText(_ text: String, at point: NSPoint, size: CGFloat, weight: NSFont.Weight, width: CGFloat,
                          color: NSColor, lines: Int = 1) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = lines > 1 ? .byWordWrapping : .byTruncatingTail
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let limit = ceil(size * 1.32) * CGFloat(lines)
        let height = min(limit, ceil(string.boundingRect(with: NSSize(width: width, height: 200), options: options).height))
        string.draw(with: NSRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height), options: options)
    }
}
