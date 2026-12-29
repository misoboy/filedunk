import Foundation

/// 0번 조각의 가운데가 12시, 번호는 시계 방향. 좌표는 y가 위로 커지는 기준.
public struct DonutGeometry: Sendable {
    public var inner: Double
    public var outer: Double
    public init(inner: Double, outer: Double) { self.inner = inner; self.outer = outer }

    public func slice(dx: Double, dy: Double, count: Int) -> Int? {
        let distance = (dx * dx + dy * dy).squareRoot()
        guard count > 0, distance >= inner, distance <= outer else { return nil }
        let step = 2 * Double.pi / Double(count)
        var angle = atan2(dx, dy) + step / 2
        if angle < 0 { angle += 2 * .pi }
        return Int(angle / step) % count
    }

    /// 조각 가운데의 각도(라디안, 12시에서 시계 방향).
    public static func midAngle(_ index: Int, count: Int) -> Double {
        2 * .pi * Double(index) / Double(max(count, 1))
    }
}
