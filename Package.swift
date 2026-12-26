// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CoveDock",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "DockCore"),
        .executableTarget(name: "CoveDock", dependencies: ["DockCore"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "DockCoreTests", dependencies: ["DockCore"]),
        .testTarget(name: "CoveDockTests", dependencies: ["CoveDock", "DockCore"]),
    ]
)
