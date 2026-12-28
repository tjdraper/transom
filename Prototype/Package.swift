// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TransomPrototype",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "TransomCore", targets: ["TransomCore"])],
    targets: [
        .target(
            name: "TreeSitter",
            path: "ThirdParty/tree-sitter/lib",
            sources: ["src/lib.c"],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("src"), .unsafeFlags(["-O2", "-w"])]
        ),
        .target(
            name: "TreeSitterPHP",
            path: "ThirdParty/tree-sitter-php",
            sources: ["php/src/parser.c", "php/src/scanner.c"],
            publicHeadersPath: "bindings/swift",
            cSettings: [.headerSearchPath("php/src"), .unsafeFlags(["-O2", "-w"])]
        ),
        .target(
            name: "TransomCore",
            dependencies: ["TreeSitter", "TreeSitterPHP"],
            path: "Core",
            exclude: ["tests"],
            sources: ["src"],
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("../ThirdParty"),
                .unsafeFlags(["-O2", "-Wall", "-Wextra", "-Wpedantic"]),
            ]
        ),
        .executableTarget(name: "CoreTests", dependencies: ["TransomCore"], path: "Core/tests"),
    ],
    cxxLanguageStandard: .cxx20
)
