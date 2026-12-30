// swift-tools-version: 6.2
import PackageDescription

let warnings = ["-Wall", "-Wextra", "-Wpedantic", "-Werror"]

// Builds the core for the Apple app. CMakeLists.txt builds it for the Linux app.
let package = Package(
    name: "Core",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "TransomCore", targets: ["TransomCore"])],
    dependencies: [.package(path: "../Grammars"), .package(path: "../RE2")],
    targets: [
        .target(
            name: "TransomCore",
            dependencies: [
                .product(name: "Grammars", package: "Grammars"), .product(name: "RE2", package: "RE2"),
            ],
            path: ".",
            exclude: ["CMakeLists.txt", "cmake", "tests", "SwiftTests"],
            sources: ["src"],
            publicHeadersPath: "include",
            // Optimized in Debug builds too, since typing in one would otherwise lag.
            cxxSettings: [.headerSearchPath("src"), .unsafeFlags(["-O2"] + warnings)]
        ),
        // A library, so that the Swift tests can run it on an iPhone.
        .target(
            name: "SampleChecks",
            dependencies: ["TransomCore", .product(name: "Grammars", package: "Grammars")],
            path: "tests/Samples",
            cxxSettings: [.unsafeFlags(warnings)]
        ),
        .executableTarget(
            name: "CoreTests",
            dependencies: ["TransomCore", "SampleChecks"],
            path: "tests",
            exclude: ["Samples", "Speed"],
            cxxSettings: [.unsafeFlags(warnings)]
        ),
        .executableTarget(
            name: "Speed",
            dependencies: ["TransomCore"],
            path: "tests/Speed",
            cxxSettings: [.unsafeFlags(warnings)]
        ),
        .testTarget(
            name: "SwiftTests",
            dependencies: ["TransomCore", "SampleChecks"],
            path: "SwiftTests",
            swiftSettings: [.interoperabilityMode(.Cxx)]
        ),
    ],
    cxxLanguageStandard: .cxx20
)
