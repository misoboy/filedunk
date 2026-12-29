// 앱 아이콘을 그린다: swift scripts/make-icon.swift  → Resources/AppIcon.icns
import AppKit

func draw(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(srgbRed: 0.27, green: 0.47, blue: 1, alpha: 1), ending: NSColor(srgbRed: 0.12, green: 0.24, blue: 0.80, alpha: 1))!
        .draw(in: tile, angle: -90)
    // 떨어진 조각 여섯 개로 된 도넛. 맨 위 조각이 고른 조각이다.
    let center = NSPoint(x: 512 * s, y: 512 * s)
    for index in 0..<6 {
        let middle = 90 - CGFloat(index) * 60
        let slice = NSBezierPath()
        slice.appendArc(withCenter: center, radius: 300 * s, startAngle: middle - 24, endAngle: middle + 24)
        slice.appendArc(withCenter: center, radius: 170 * s, startAngle: middle + 20, endAngle: middle - 20, clockwise: true)
        slice.close()
        slice.lineJoinStyle = .round
        slice.lineWidth = 36 * s
        let color = index == 0 ? NSColor(srgbRed: 1, green: 0.80, blue: 0.25, alpha: 1) : .white
        color.set()
        slice.fill()
        slice.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FileDunk-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(CGFloat(size)).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(CGFloat(size * 2)).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", folder.path, "-o", "Resources/AppIcon.icns"])
tool.waitUntilExit()
try FileManager.default.removeItem(at: folder)
exit(tool.terminationStatus)
