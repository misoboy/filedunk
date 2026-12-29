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
    private let fps = 15.0
    private lazy var wallpaper = image(size, scale: 1.25) { self.drawWallpaper() }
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
        // 한 번 받은 결과를 남겨 두면 그림만 다시 그릴 수 있다.
        let saved = folder.appendingPathComponent("panels", isDirectory: true)
        let marker = saved.appendingPathComponent("result.txt")
        if !FileManager.default.fileExists(atPath: marker.path) {
            let result = try await analyze(action, files, saved)
            try result.path.write(to: marker, atomically: true, encoding: .utf8)
        }
        panels = try FileManager.default.contentsOfDirectory(at: saved, includingPropertiesForKeys: nil).filter { $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
                guard let image = NSImage(contentsOf: file), let rep = image.representations.first else { return nil }
                image.size = NSSize(width: rep.pixelsWide / 2, height: rep.pixelsHigh / 2)
                return image
            }
        try render(files: files, action: action, result: URL(fileURLWithPath: String(contentsOf: marker, encoding: .utf8)))
    }

    /// 에이전트가 일하는 동안 진행 창을 계속 저장한다. 그림에서는 이것을 빨리 돌려 보여 준다.
    private func analyze(_ action: FileDunkAction, _ files: [URL], _ saved: URL) async throws -> URL {
        try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        let host = NSHostingView(rootView: JobListView(center: center))
        window.contentView = host
        center.add(action, files: files)
        var count = 0
        while let job = center.jobs.first {
            if job.state == .failed { throw FileDunkError(job.status) }
            let finished = job.state == .done
            try await Task.sleep(nanoseconds: finished ? 600_000_000 : 250_000_000)
            host.setFrameSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let rep = bitmap(host.bounds.size, scale: 2)
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: saved.appendingPathComponent(String(format: "%05d.png", count)))
            count += 1
            if finished { return job.results[0] }
        }
        throw FileDunkError("no result")
    }

    // MARK: 장면

    private let finder = NSRect(x: 34, y: 78, width: 440, height: 440)
    private func spot(_ index: Int) -> NSPoint {
        NSPoint(x: finder.minX + 112 + CGFloat(index % 2) * 200, y: finder.maxY - 118 - CGFloat(index / 2) * 172)
    }

    private func render(files: [URL], action: FileDunkAction, result: URL) throws {
        donut.actions = { [store] in store.enabledActions }
        donut.agentName = { [store] _ in store.destination }
        donut.preview(files: files)
        let slices = ActionLibrary.matching(files, in: store.enabledActions)
        let angle = DonutGeometry.midAngle(slices.firstIndex(of: action) ?? 0, count: slices.count)
        let text = article(try String(contentsOf: result, encoding: .utf8))
        let logs = try files.map { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n").map(String.init) }

        let open = NSPoint(x: 560, y: 300)
        let drop = NSPoint(x: open.x + sin(angle) * 112, y: open.y + cos(angle) * 112 + 8)
        let grab = NSPoint(x: spot(0).x + 8, y: spot(0).y)
        // 장면이 바뀌는 시각(초)
        let shrink = 4.6, lift = 6.2, press = 7.5, dropped = 9.4, done = 12.6, reading = 13.7, end = 19.5
        let running = max(1, panels.count - 1)

        for frame in 0..<Int(end * fps) {
            let time = Double(frame) / fps
            let cursor = path(time, [(5.4, NSPoint(x: 330, y: 170)), (6.0, grab), (lift, grab), (7.4, open), (8.2, open), (9.1, drop)])
            try save(frame) {
                self.wallpaper.draw(in: NSRect(origin: .zero, size: self.size))
                self.drawMenuBar()

                if time >= shrink {
                    let shown = self.ease((time - shrink) / 0.4)
                    self.layer(alpha: shown, scale: 0.94 + 0.06 * shown, about: NSPoint(x: self.finder.midX, y: self.finder.midY)) {
                        self.drawWindow(self.finder, "Logs")
                        for (index, file) in files.enumerated() where time >= shrink + 0.55 {
                            self.drawFile(file, at: self.spot(index), selected: time > 6.0 && time < done, faded: time > lift && time < dropped)
                        }
                        if time >= done {
                            let pop = self.spring((time - done) / 0.7)
                            self.drawGlow(at: self.spot(2), (time - done) / 0.9)
                            self.layer(alpha: min(1, pop), scale: max(0.01, pop), about: self.spot(2)) { self.drawFile(result, at: self.spot(2), selected: true) }
                        }
                    }
                }

                // 로그 두 개가 열려 한 줄씩 찍히고, 파일 아이콘으로 줄어든다.
                let frames = [NSRect(x: 60, y: 326, width: 700, height: 222), NSRect(x: 200, y: 122, width: 700, height: 148)]
                for (index, lines) in logs.enumerated() where time < shrink + 0.6 {
                    let start = index == 0 ? 0.0 : 1.9
                    guard time >= start else { continue }
                    let appear = self.spring((time - start + 0.02) / 0.6), leave = self.ease((time - shrink) / 0.6)
                    let rect = frames[index], target = self.spot(index)
                    let center = NSPoint(x: rect.midX + (target.x - rect.midX) * leave, y: rect.midY + (target.y - rect.midY) * leave)
                    self.layer(alpha: min(1, appear) * (1 - leave * leave), scale: (0.85 + 0.15 * appear) * (1 - 0.9 * leave), about: NSPoint(x: rect.midX, y: rect.midY),
                               move: NSPoint(x: center.x - rect.midX, y: center.y - rect.midY)) {
                        self.drawLog(rect, files[index].lastPathComponent, lines, shown: (time - start - 0.35) / 0.2)
                    }
                }

                if time >= press && time < dropped + 0.35 {
                    let grow = self.spring((time - press + 0.03) / 0.6), swallow = self.ease((time - dropped) / 0.35)
                    self.donut.select(at: NSPoint(x: cursor.x - open.x + 186, y: cursor.y - open.y + 186))
                    let picture = self.snapshot(self.donut)
                    self.layer(alpha: min(1, grow) * (1 - swallow), scale: max(0.01, grow * (1 - 0.35 * swallow)), about: open) {
                        picture.draw(in: NSRect(x: open.x - 186, y: open.y - 186, width: 372, height: 372))
                    }
                }
                if time >= lift && time < dropped + 0.3 {
                    let sink = self.ease((time - dropped) / 0.3)
                    self.layer(alpha: 1 - sink, scale: 1 - 0.8 * sink, about: cursor) { self.drawDragged(files, at: cursor) }
                }
                if time >= dropped { self.drawRipple(at: drop, (time - dropped) / 0.6) }

                if time >= dropped + 0.3, let last = self.panels.last {
                    let progress = (time - dropped - 0.3) / (done - dropped - 0.3)
                    let picture = time >= done ? last : self.panels[min(running - 1, Int(progress * Double(running)))]
                    let slide = CGFloat(self.ease((time - dropped - 0.3) / 0.35))
                    let hidden: CGFloat = (1 - slide) * 360
                    let corner = NSPoint(x: self.size.width - picture.size.width - 4 + hidden, y: self.size.height - 30 - picture.size.height)
                    picture.draw(at: corner, from: .zero, operation: .sourceOver, fraction: slide)
                }

                if time >= reading {
                    let rect = NSRect(x: 336, y: 70, width: 604, height: 432)
                    let grow = self.ease((time - reading) / 0.45), from = self.spot(2)
                    self.layer(alpha: grow, scale: 0.1 + 0.9 * grow, about: NSPoint(x: rect.midX, y: rect.midY),
                               move: NSPoint(x: (from.x - rect.midX) * (1 - grow), y: (from.y - rect.midY) * (1 - grow))) {
                        self.drawResult(rect, result, text, shown: (time - reading - 0.4) / 1.6)
                    }
                }

                self.drawCaptions(time, [(0.4, L("주문 조회가 500 오류로 실패했어요. 로그는 두 개예요.")), (5.0, L("두 파일을 끌면서")), (press, L("Control을 누르고")),
                                         (8.3, L("원인 분석에 놓으면")), (dropped + 0.3, L("내 맥의 AI가 사본을 읽어요 (기다리는 시간은 줄였어요)")),
                                         (done, L("원본 옆에 결과 파일이 생겨요")), (reading + 0.5, L("유력한 원인은 DB 로그에 있던 배치 작업이에요"))], key: press..<8.3)
                if time >= 5.4 && time < done { NSCursor.arrow.image.draw(at: NSPoint(x: cursor.x - 4, y: cursor.y - 18), from: .zero, operation: .sourceOver, fraction: 1) }
            }
        }
    }

    // MARK: 움직임

    private func ease(_ value: Double) -> Double { let t = min(1, max(0, value)); return t * t * (3 - 2 * t) }
    /// 살짝 넘쳤다가 제자리로 돌아온다.
    private func spring(_ value: Double) -> Double { value <= 0 ? 0 : value >= 1 ? 1 : 1 - exp(-6 * value) * cos(9 * value) }

    private func path(_ time: Double, _ stops: [(Double, NSPoint)]) -> NSPoint {
        for (a, b) in zip(stops, stops.dropFirst()) where time < b.0 {
            let t = ease((time - a.0) / (b.0 - a.0))
            // 곧게 가지 않고 살짝 휘어 간다.
            return NSPoint(x: a.1.x + (b.1.x - a.1.x) * t, y: a.1.y + (b.1.y - a.1.y) * t + sin(t * .pi) * min(26, abs(b.1.x - a.1.x) * 0.1))
        }
        return stops.last!.1
    }

    private func layer(alpha: Double, scale: Double, about center: NSPoint, move: NSPoint = .zero, _ draw: () -> Void) {
        guard alpha > 0.01, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: center.x + move.x, y: center.y + move.y)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -center.x, y: -center.y)
        if alpha < 0.99 { context.setAlpha(alpha); context.beginTransparencyLayer(auxiliaryInfo: nil) }
        draw()
        if alpha < 0.99 { context.endTransparencyLayer() }
        context.restoreGState()
    }

    // MARK: 그리기

    private func rgb(_ hex: Int, _ alpha: Double = 1) -> NSColor {
        NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
    }

    /// 해 질 녘 능선.
    private func drawWallpaper() {
        NSGradient(colors: [rgb(0x1B1F4B), rgb(0x51357F), rgb(0xC25B86), rgb(0xFFB37A)], atLocations: [0, 0.4, 0.75, 1], colorSpace: .sRGB)!
            .draw(in: NSRect(origin: .zero, size: size), angle: -90)
        // GIF에서 번진 빛은 줄무늬가 되므로 원을 겹쳐 그린다.
        for (radius, alpha) in [(190.0, 0.10), (135, 0.14), (84, 1)] {
            rgb(0xFFDDA6, alpha).setFill()
            NSBezierPath(ovalIn: NSRect(x: 720 - radius, y: 345 - radius, width: radius * 2, height: radius * 2)).fill()
        }
        let ridges: [(Double, Double, Double, Int, Int)] = [(300, 46, 0.4, 0x8E4A86, 0x5D3A80), (225, 54, 2.1, 0x5A377F, 0x3A2A69),
                                                          (150, 48, 4.0, 0x37295F, 0x231F50), (78, 34, 5.6, 0x1F1C47, 0x12122F)]
        for (height, wave, phase, top, bottom) in ridges {
            let ridge = NSBezierPath()
            ridge.move(to: .zero)
            for x in stride(from: 0.0, through: size.width, by: 6) {
                ridge.line(to: NSPoint(x: x, y: height + sin(x / 170 + phase) * wave + sin(x / 61 + phase * 2) * wave * 0.28))
            }
            ridge.line(to: NSPoint(x: size.width, y: 0))
            ridge.close()
            NSGradient(starting: rgb(top), ending: rgb(bottom))!.draw(in: ridge, angle: -90)
        }
    }

    private func drawMenuBar() {
        rgb(0x14122E, 0.55).setFill()
        NSRect(x: 0, y: size.height - 26, width: size.width, height: 26).fill()
        for (index, name) in ["Finder", "File", "Edit", "View", "Go"].enumerated() {
            label(name, NSRect(x: 20 + CGFloat(index) * 52, y: size.height - 22, width: 60, height: 17), 13, index == 0 ? .bold : .regular, .left, .white)
        }
        label("10:12", NSRect(x: size.width - 66, y: size.height - 22, width: 50, height: 17), 13, .medium, .right, .white)
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold).applying(.init(paletteColors: [.white]))
        NSImage(systemSymbolName: "circle.circle", accessibilityDescription: nil)?.withSymbolConfiguration(config)?
            .draw(at: NSPoint(x: size.width - 96, y: size.height - 22), from: .zero, operation: .sourceOver, fraction: 1)
    }

    private func drawWindow(_ rect: NSRect, _ title: String, dark: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 26
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.set()
        (dark ? rgb(0x16182A) : rgb(0xFBFBFD)).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (index, color) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            rgb(color).setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.minX + 14 + CGFloat(index) * 19, y: rect.maxY - 26, width: 12, height: 12)).fill()
        }
        label(title, NSRect(x: rect.minX + 78, y: rect.maxY - 29, width: rect.width - 92, height: 18), 13, .semibold, .left, dark ? .white : .black)
        (dark ? NSColor.white : .black).withAlphaComponent(0.1).setFill()
        NSRect(x: rect.minX, y: rect.maxY - 41, width: rect.width, height: 1).fill()
    }

    /// 로그 내용을 한 줄씩 보여 주고 중요한 낱말에 색을 입힌다.
    private func drawLog(_ rect: NSRect, _ title: String, _ lines: [String], shown: Double) {
        drawWindow(rect, title, dark: true)
        for (index, line) in lines.enumerated() where Double(index) <= shown {
            let y = rect.maxY - 70 - CGFloat(index) * 27
            let error = line.contains(" ERROR "), lock = line.contains("AccessExclusiveLock")
            if error || lock {
                (error ? rgb(0xFF4D5E, 0.2) : rgb(0xFFB020, 0.18)).setFill()
                NSBezierPath(roundedRect: NSRect(x: rect.minX + 10, y: y - 5, width: rect.width - 20, height: 25), xRadius: 5, yRadius: 5).fill()
            }
            let text = NSMutableAttributedString(string: line, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular), .foregroundColor: rgb(0xD5D9EC)])
            for (word, color) in [("ERROR", 0xFF6B78), ("WARN", 0xFFC24B), ("INFO", 0x6FD08C), ("LOG", 0x7DB4FF), ("PoolTimeout", 0xFF8A94), ("500", 0xFF8A94),
                                  ("AccessExclusiveLock", 0xFFC24B), ("307000 ms", 0xFFC24B)] {
                let range = (line as NSString).range(of: word)
                if range.location != NSNotFound { text.addAttributes([.foregroundColor: rgb(color), .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .bold)], range: range) }
            }
            text.addAttribute(.foregroundColor, value: rgb(0x7F86A8), range: NSRange(location: 0, length: min(8, line.utf16.count)))
            text.draw(at: NSPoint(x: rect.minX + 18, y: y - 1))
        }
    }

    private func drawFile(_ file: URL, at spot: NSPoint, selected: Bool, faded: Bool = false) {
        layer(alpha: faded ? 0.45 : 1, scale: 1, about: spot) {
            drawPage(file.pathExtension, NSRect(x: spot.x - 34, y: spot.y - 32, width: 68, height: 86))
            let name = file.lastPathComponent
            let width = min(186, (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]).width + 14)
            if selected {
                rgb(0x0A6CFF).setFill()
                NSBezierPath(roundedRect: NSRect(x: spot.x - width / 2, y: spot.y - 59, width: width, height: 21), xRadius: 5, yRadius: 5).fill()
            }
            label(name, NSRect(x: spot.x - width / 2, y: spot.y - 58, width: width, height: 18), 13, .medium, .center, selected ? .white : .black)
        }
    }

    /// 로그는 어두운 종이, 결과는 밝은 종이로 그린다.
    private func drawPage(_ ext: String, _ rect: NSRect) {
        let log = ext == "log", fold = rect.width * 0.27
        let page = NSBezierPath()
        page.move(to: NSPoint(x: rect.minX, y: rect.minY))
        page.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        page.line(to: NSPoint(x: rect.maxX, y: rect.maxY - fold))
        page.line(to: NSPoint(x: rect.maxX - fold, y: rect.maxY))
        page.line(to: NSPoint(x: rect.minX, y: rect.maxY))
        page.close()
        page.lineJoinStyle = .round
        page.lineWidth = 4
        let color = log ? rgb(0x272B45) : rgb(0x3D7BFF)
        color.set()
        page.fill()
        page.stroke()
        NSColor.white.withAlphaComponent(0.35).setFill()
        let corner = NSBezierPath()
        corner.move(to: NSPoint(x: rect.maxX - fold, y: rect.maxY))
        corner.line(to: NSPoint(x: rect.maxX - fold, y: rect.maxY - fold))
        corner.line(to: NSPoint(x: rect.maxX, y: rect.maxY - fold))
        corner.close()
        corner.fill()
        let unit = rect.width / 68
        for (line, share) in [0.42, 0.72, 0.56, 0.66].enumerated() {
            (log && line == 1 ? rgb(0xFF6B78) : NSColor.white.withAlphaComponent(0.55)).setFill()
            NSRect(x: rect.minX + 9 * unit, y: rect.maxY - (20 + CGFloat(line) * 10) * unit, width: (rect.width - 18 * unit) * share, height: 3.4 * unit).fill()
        }
        label(ext.uppercased(), NSRect(x: rect.minX, y: rect.minY + 5 * unit, width: rect.width, height: 19 * unit), 13.5 * unit, .heavy, .center, .white)
    }

    private func drawDragged(_ files: [URL], at cursor: NSPoint) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        for (index, file) in files.enumerated().reversed() {
            context.saveGState()
            context.translateBy(x: cursor.x + 38, y: cursor.y - 44)
            context.rotate(by: index == 0 ? 0.09 : -0.13)
            drawPage(file.pathExtension, NSRect(x: -20 + CGFloat(index) * 9, y: -26 - CGFloat(index) * 3, width: 40, height: 51))
            context.restoreGState()
        }
        rgb(0xFF3B30).setFill()
        NSBezierPath(ovalIn: NSRect(x: cursor.x + 58, y: cursor.y - 24, width: 21, height: 21)).fill()
        label("\(files.count)", NSRect(x: cursor.x + 58, y: cursor.y - 21, width: 21, height: 16), 12.5, .bold, .center, .white)
    }

    private func drawRipple(at point: NSPoint, _ progress: Double) {
        guard progress < 1 else { return }
        for delay in [0.0, 0.25] where progress > delay {
            let t = (progress - delay) / (1 - delay), radius = 14 + 90 * ease(t)
            let ring = NSBezierPath(ovalIn: NSRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            ring.lineWidth = 5 * (1 - t) + 0.5
            NSColor.white.withAlphaComponent(0.8 * (1 - t)).setStroke()
            ring.stroke()
        }
    }

    /// 새 파일이 생길 때 사방으로 퍼지는 빛.
    private func drawGlow(at point: NSPoint, _ progress: Double) {
        guard progress > 0, progress < 1 else { return }
        for index in 0..<12 {
            let angle = Double(index) * .pi / 6, near = 50 + 34 * ease(progress), far = near + 16 * (1 - progress)
            let ray = NSBezierPath()
            ray.move(to: NSPoint(x: point.x + cos(angle) * near, y: point.y + 8 + sin(angle) * near))
            ray.line(to: NSPoint(x: point.x + cos(angle) * far, y: point.y + 8 + sin(angle) * far))
            ray.lineWidth = 4
            ray.lineCapStyle = .round
            rgb(index % 2 == 0 ? 0x3D7BFF : 0xFFB020, 1 - progress).setStroke()
            ray.stroke()
        }
    }

    private func drawCaptions(_ time: Double, _ items: [(Double, String)], key: Range<Double>) {
        guard let index = items.lastIndex(where: { $0.0 <= time }) else { return }
        let next = index + 1 < items.count ? items[index + 1].0 : .infinity
        let shown = ease((time - items[index].0) / 0.25) * (1 - ease((time - next + 0.15) / 0.15))
        let font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        let width = (items[index].1 as NSString).size(withAttributes: [.font: font]).width
        let keyWidth: CGFloat = key.contains(time) ? 118 : 0
        let rect = NSRect(x: (size.width - width - keyWidth) / 2 - 22, y: 15, width: width + keyWidth + 44, height: 42)
        layer(alpha: shown, scale: 1, about: .zero, move: NSPoint(x: 0, y: (1 - shown) * -8)) {
            rgb(0x0E0D24, 0.86).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 21, yRadius: 21).fill()
            if keyWidth > 0 {
                let down = ease((time - key.lowerBound) / 0.15)
                let cap = NSRect(x: rect.minX + 16, y: rect.minY + 8 - 2 * down, width: 100, height: 28)
                rgb(0x0A6CFF).setFill()
                NSBezierPath(roundedRect: cap, xRadius: 7, yRadius: 7).fill()
                label("⌃ control", NSRect(x: cap.minX, y: cap.minY + 4, width: cap.width, height: 20), 15, .bold, .center, .white)
            }
            label(items[index].1, NSRect(x: rect.minX + 22 + keyWidth, y: rect.minY + 10, width: width + 4, height: 24), 18, .semibold, .left, .white)
        }
    }

    /// 결과 글이 위에서부터 나타난다.
    private func drawResult(_ rect: NSRect, _ file: URL, _ text: NSAttributedString, shown: Double) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        drawWindow(rect, file.lastPathComponent)
        let body = NSRect(x: rect.minX + 24, y: rect.minY + 14, width: rect.width - 48, height: rect.height - 68)
        context.saveGState()
        let height = body.height * ease(shown)
        context.clip(to: NSRect(x: body.minX, y: body.maxY - height, width: body.width, height: height))
        text.draw(with: body, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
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

    private func bitmap(_ size: NSSize, scale: Double) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        return rep
    }

    private func draw(_ rep: NSBitmapImageRep, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance(body)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func image(_ size: NSSize, scale: Double, _ body: () -> Void) -> NSImage {
        let rep = bitmap(size, scale: scale)
        draw(rep, body)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private func snapshot(_ view: NSView) -> NSImage {
        let rep = bitmap(view.bounds.size, scale: 2)
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    private func save(_ frame: Int, _ body: () -> Void) throws {
        let rep = bitmap(size, scale: 1.25)
        draw(rep, body)
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(String(format: "f-%04d.png", frame)))
    }
}
