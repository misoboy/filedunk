import AppKit
import FileDunkCore
import SwiftUI

/// 개발용. README에 넣는 움직이는 그림의 장면을 그린다. `scripts/record-demo.sh`가 쓴다.
/// 도넛과 진행 창은 앱의 진짜 화면이고 결과도 에이전트가 실제로 만든 글이다. Finder, 커서, 결과를 보여 주는 창은 여기서 그린다.
@MainActor
final class Demo {
    private let folder: URL
    private let store: Store
    private let center: JobCenter
    private let size = NSSize(width: 960, height: 600)
    private let fps = 12.0
    private let donut = DonutView(frame: NSRect(x: 0, y: 0, width: 372, height: 372))
    private let window: NSWindow
    private var panels: [NSImage] = []

    init(folder: URL, store: Store, center: JobCenter) {
        self.folder = folder
        self.store = store
        self.center = center
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        donut.appearance = NSAppearance(named: .aqua)
    }

    func run() async throws {
        let files = ["app.log", "db.log"].map { folder.appendingPathComponent($0) }
        guard let action = store.enabledActions.first(where: { $0.id == "root-cause" }) else { throw FileDunkError("root-cause") }
        store.detect()
        _ = try await store.choice(for: action)

        let host = NSHostingView(rootView: JobListView(center: center))
        window.contentView = host
        center.add(action, files: files)
        var status = ""
        while let job = center.jobs.first {
            if job.status != status {
                status = job.status
                try await Task.sleep(nanoseconds: 400_000_000)
                host.setFrameSize(host.fittingSize)
                host.layoutSubtreeIfNeeded()
                panels.append(snapshot(host))
            }
            if job.state == .failed { throw FileDunkError(job.status) }
            if job.state == .done, job.status == status { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard let result = center.jobs.first?.results.first else { throw FileDunkError("no result") }
        try render(files: files, action: action, result: result)
    }

    // MARK: 장면

    private func render(files: [URL], action: FileDunkAction, result: URL) throws {
        donut.actions = { [store] in store.enabledActions }
        donut.agentName = { [store] _ in store.destination }
        let slices = ActionLibrary.matching(files, in: store.enabledActions)
        let angle = DonutGeometry.midAngle(slices.firstIndex(of: action) ?? 0, count: slices.count)
        let text = article(try String(contentsOf: result, encoding: .utf8))

        let start = NSPoint(x: 300, y: 200), grab = NSPoint(x: 150, y: 372), open = NSPoint(x: 500, y: 290)
        let drop = NSPoint(x: open.x + sin(angle) * 116, y: open.y + cos(angle) * 116)
        let done = 7.4
        for frame in 0..<Int(14.0 * fps) {
            let time = Double(frame) / fps
            let cursor = path(time, [(0.3, start), (1.0, grab), (1.3, grab), (2.4, open), (3.3, open), (4.1, drop)])
            let dragging = time > 1.2 && time < 4.6
            try save(frame) {
                self.drawDesktop()
                self.drawFinder(files, selected: time > 1.0, result: time >= done ? result : nil)
                if time >= 2.8 && time < 4.6 {
                    self.donut.preview(files: files)
                    self.donut.select(at: NSPoint(x: cursor.x - open.x + 186, y: cursor.y - open.y + 186))
                    self.snapshot(self.donut).draw(in: NSRect(x: open.x - 186, y: open.y - 186, width: 372, height: 372),
                                                   from: .zero, operation: .sourceOver, fraction: min(1, (time - 2.7) * 5))
                }
                if dragging { self.drawDragged(files, at: cursor) }
                if time >= 4.7, let last = self.panels.last {
                    let running = self.panels.dropLast()
                    let step = min(running.count - 1, Int((time - 4.7) / (done - 4.7) * Double(running.count)))
                    let image = time >= done || running.isEmpty ? last : running[max(0, step)]
                    image.draw(at: NSPoint(x: self.size.width - image.size.width - 6, y: self.size.height - image.size.height - 6),
                               from: .zero, operation: .sourceOver, fraction: 1)
                }
                if time >= 8.6 { self.drawResult(result, text, alpha: min(1, (time - 8.6) * 4)) }
                if time > 1.6 && time < 4.6 { self.drawKey(pressed: time >= 2.7) }
                if time < 8.6 { NSCursor.arrow.image.draw(at: NSPoint(x: cursor.x - 4, y: cursor.y - 18), from: .zero, operation: .sourceOver, fraction: 1) }
            }
        }
    }

    /// 시각과 위치를 이어 부드럽게 움직인다.
    private func path(_ time: Double, _ stops: [(Double, NSPoint)]) -> NSPoint {
        for (a, b) in zip(stops, stops.dropFirst()) where time < b.0 {
            let t = max(0, (time - a.0) / (b.0 - a.0)), ease = t * t * (3 - 2 * t)
            return NSPoint(x: a.1.x + (b.1.x - a.1.x) * ease, y: a.1.y + (b.1.y - a.1.y) * ease)
        }
        return stops.last!.1
    }

    // MARK: 그리기

    private func drawDesktop() {
        NSGradient(starting: NSColor(srgbRed: 0.84, green: 0.89, blue: 0.98, alpha: 1), ending: NSColor(srgbRed: 0.70, green: 0.78, blue: 0.95, alpha: 1))!
            .draw(in: NSRect(origin: .zero, size: size), angle: -60)
    }

    private func drawWindow(_ rect: NSRect, _ title: String) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 22
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.minX + 14 + CGFloat(index) * 19, y: rect.maxY - 26, width: 12, height: 12)).fill()
        }
        label(title, NSRect(x: rect.minX + 76, y: rect.maxY - 29, width: rect.width - 90, height: 18), 13, .semibold, .left)
        NSColor(white: 0, alpha: 0.08).setFill()
        NSRect(x: rect.minX, y: rect.maxY - 41, width: rect.width, height: 1).fill()
    }

    private func drawFinder(_ files: [URL], selected: Bool, result: URL?) {
        let rect = NSRect(x: 40, y: 60, width: 440, height: 440)
        drawWindow(rect, "Logs")
        for (index, file) in (files + (result.map { [$0] } ?? [])).enumerated() {
            let spot = NSPoint(x: rect.minX + 110 + CGFloat(index % 2) * 200, y: 380 - CGFloat(index / 2) * 170)
            drawFile(file, at: spot, selected: index < files.count ? selected && result == nil : true)
        }
    }

    private func drawFile(_ file: URL, at spot: NSPoint, selected: Bool) {
        drawPage(file.pathExtension, NSRect(x: spot.x - 32, y: spot.y - 30, width: 64, height: 80))
        let name = file.lastPathComponent
        let width = min(190, (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .medium)]).width + 14)
        if selected {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: spot.x - width / 2, y: spot.y - 56, width: width, height: 20), xRadius: 5, yRadius: 5).fill()
        }
        label(name, NSRect(x: spot.x - width / 2, y: spot.y - 55, width: width, height: 17), 12.5, .medium, .center, selected ? .white : .black)
    }

    private func drawPage(_ ext: String, _ rect: NSRect) {
        let page = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        NSColor.white.setFill()
        page.fill()
        NSColor(white: 0, alpha: 0.22).setStroke()
        page.stroke()
        NSColor(white: 0, alpha: 0.13).setFill()
        for line in 0..<4 { NSRect(x: rect.minX + 11, y: rect.maxY - 17 - CGFloat(line) * 9, width: rect.width - (line == 3 ? 34 : 22), height: 3).fill() }
        label(ext.uppercased(), NSRect(x: rect.minX, y: rect.minY + 8, width: rect.width, height: 17), 12, .bold, .center, .controlAccentColor)
    }

    private func drawDragged(_ files: [URL], at cursor: NSPoint) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setAlpha(0.8)
        for (index, file) in files.enumerated().reversed() {
            drawPage(file.pathExtension, NSRect(x: cursor.x + 10 + CGFloat(index) * 9, y: cursor.y - 66 - CGFloat(index) * 7, width: 44, height: 56))
        }
        context.restoreGState()
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: NSRect(x: cursor.x + 52, y: cursor.y - 22, width: 20, height: 20)).fill()
        label("\(files.count)", NSRect(x: cursor.x + 52, y: cursor.y - 20, width: 20, height: 16), 12, .bold, .center, .white)
    }

    private func drawKey(pressed: Bool) {
        let rect = NSRect(x: size.width - 200, y: pressed ? 40 : 43, width: 150, height: 52)
        (pressed ? NSColor.controlAccentColor : NSColor.white).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 11, yRadius: 11).fill()
        label("⌃ control", NSRect(x: rect.minX, y: rect.minY + 14, width: rect.width, height: 24), 18, .semibold, .center, pressed ? .white : .black)
    }

    private func drawResult(_ file: URL, _ text: NSAttributedString, alpha: Double) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = NSRect(x: 330, y: 24, width: 606, height: 470)
        context.saveGState()
        context.setAlpha(alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        drawWindow(rect, file.lastPathComponent)
        let body = NSRect(x: rect.minX + 24, y: rect.minY + 14, width: rect.width - 48, height: rect.height - 70)
        text.draw(with: body, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// 마크다운 기호만 걷어 낸 결과 글. 내용은 바꾸지 않는다.
    private func article(_ source: String) -> NSAttributedString {
        let output = NSMutableAttributedString()
        for (index, raw) in source.components(separatedBy: "\n").enumerated() where !raw.trimmingCharacters(in: .whitespaces).isEmpty {
            let heading = raw.hasPrefix("#"), verdict = index == 0
            var line = raw.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if heading { line = line.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
            line = line.replacingOccurrences(of: "^(\\s*)- ", with: "$1• ", options: .regularExpression)
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 5
            style.paragraphSpacingBefore = heading ? 9 : 0
            style.lineSpacing = 2
            output.append(NSAttributedString(string: line + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: verdict ? 19 : heading ? 16 : 14, weight: verdict || heading ? .bold : .regular),
                .foregroundColor: verdict ? NSColor.controlAccentColor : NSColor(white: 0.12, alpha: 1), .paragraphStyle: style]))
        }
        return output
    }

    private func label(_ text: String, _ rect: NSRect, _ size: CGFloat, _ weight: NSFont.Weight, _ alignment: NSTextAlignment, _ color: NSColor = .black) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingMiddle
        (text as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
    }

    // MARK: 저장

    private func bitmap(_ size: NSSize) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        return rep
    }

    private func snapshot(_ view: NSView) -> NSImage {
        let rep = bitmap(view.bounds.size)
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    private func save(_ frame: Int, _ draw: () -> Void) throws {
        let rep = bitmap(size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance(draw)
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(String(format: "f-%04d.png", frame)))
    }
}
