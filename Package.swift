// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lightview",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LightviewCore"),
        .executableTarget(name: "Lightview", dependencies: ["LightviewCore"]),
        .testTarget(name: "LightviewCoreTests", dependencies: ["LightviewCore"]),
        .testTarget(name: "LightviewTests", dependencies: ["Lightview", "LightviewCore"]),
    ]
)
