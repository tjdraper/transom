// swift-tools-version: 6.2
import PackageDescription

// RE2, for the core. CMakeLists.txt builds it for the Linux app.
let package = Package(
    name: "RE2",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "RE2", targets: ["TransomRE2"])],
    targets: [
        .target(
            name: "TransomRE2",
            path: ".",
            exclude: ["CMakeLists.txt", "LICENSE", "README.md", "checksums.txt", "source.json"],
            sources: ["re2", "util"],
            publicHeadersPath: ".",
            // Fast in Debug builds too. Its warnings are for its own authors.
            cxxSettings: [.unsafeFlags(["-O2", "-w"]), .define("NDEBUG")]
        ),
    ],
    cxxLanguageStandard: .cxx20
)
