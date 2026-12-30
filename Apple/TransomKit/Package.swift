// swift-tools-version: 6.2
import PackageDescription

// The same concurrency behavior as the app target's SWIFT_APPROACHABLE_CONCURRENCY and member import visibility.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
    // A document's text is the core's.
    .interoperabilityMode(.Cxx),
]

let swiftLint: Target.PluginUsage = .plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")

let package = Package(
    name: "TransomKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "TransomKit", targets: ["TransomKit"]),
    ],
    dependencies: [
        .package(path: "../../Core"),
        .package(url: "https://github.com/SimplyDanny/SwiftLintPlugins", exact: "0.63.2"),
    ],
    targets: [
        .target(
            name: "TransomKit",
            dependencies: [.product(name: "TransomCore", package: "Core")],
            swiftSettings: swiftSettings,
            plugins: [swiftLint]
        ),
        .testTarget(
            name: "TransomKitTests",
            dependencies: ["TransomKit"],
            swiftSettings: swiftSettings,
            plugins: [swiftLint]
        ),
    ],
    cxxLanguageStandard: .cxx20
)
