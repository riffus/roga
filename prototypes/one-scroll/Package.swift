// swift-tools-version: 6.2
import PackageDescription

let settings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]
let viewSettings = settings + [.defaultIsolation(MainActor.self)]

// GitCore, ThemeUI and DiffUI are links to RogaKit's own sources, so this
// measures the diff view that Roga ships without RogaKit having to offer it.
let package = Package(
    name: "OneScrollPrototype",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "GitCore", swiftSettings: settings),
        .target(name: "ThemeUI", swiftSettings: settings),
        .target(name: "DiffUI", dependencies: ["GitCore", "ThemeUI"], swiftSettings: viewSettings),
        .executableTarget(name: "one-scroll", dependencies: ["DiffUI", "GitCore", "ThemeUI"], swiftSettings: viewSettings),
    ]
)
