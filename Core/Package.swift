// swift-tools-version: 6.2
import PackageDescription

let warnings = ["-Wall", "-Wextra", "-Wpedantic", "-Werror"]

// Builds the core for the Apple app. CMakeLists.txt builds it for the Linux app.
let package = Package(
    name: "Core",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "TransomCore", targets: ["TransomCore"])],
    targets: [
        .target(
            name: "TransomCore",
            path: ".",
            exclude: ["CMakeLists.txt", "cmake", "tests", "SwiftTests"],
            sources: ["src"],
            publicHeadersPath: "include",
            // Optimized in Debug builds too, since typing in one would otherwise lag.
            cxxSettings: [.unsafeFlags(["-O2"] + warnings)]
        ),
        .executableTarget(
            name: "CoreTests",
            dependencies: ["TransomCore"],
            path: "tests",
            cxxSettings: [.unsafeFlags(warnings)]
        ),
        .testTarget(
            name: "SwiftTests",
            dependencies: ["TransomCore"],
            path: "SwiftTests",
            swiftSettings: [.interoperabilityMode(.Cxx)]
        ),
    ],
    cxxLanguageStandard: .cxx20
)
