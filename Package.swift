// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FileDunk",
    platforms: [.macOS(.v14)],
    targets: [
        // 화면 코드 없음. 다른 플랫폼으로 옮길 때 기준이 되는 부분이다.
        .target(name: "FileDunkCore"),
        .executableTarget(name: "FileDunk", dependencies: ["FileDunkCore"]),
        .testTarget(name: "FileDunkCoreTests", dependencies: ["FileDunkCore"]),
    ],
    swiftLanguageModes: [.v5]
)
