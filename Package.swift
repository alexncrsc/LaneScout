// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LaneScout",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LaneScoutCore"),
        .executableTarget(name: "LaneScout", dependencies: ["LaneScoutCore"]),
        .testTarget(name: "LaneScoutCoreTests", dependencies: ["LaneScoutCore"]),
    ]
)
