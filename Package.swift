// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Knock",
    platforms: [.macOS("14.4")],
    targets: [
        .target(name: "KnockCore", swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]),
        .executableTarget(name: "Knock", dependencies: ["KnockCore"]),
        .testTarget(name: "KnockCoreTests", dependencies: ["KnockCore"]),
    ]
)
