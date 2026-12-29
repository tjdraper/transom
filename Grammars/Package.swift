// swift-tools-version: 6.2
import PackageDescription

// Fast in Debug builds too. Its warnings are for the parsers' own authors.
let settings: [CSetting] = [.unsafeFlags(["-O2", "-w"]), .define("NDEBUG")]

// Tree-sitter and its parsers, for the core. CMakeLists.txt builds them for the Linux app.
let package = Package(
    name: "Grammars",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "Grammars", targets: ["TreeSitter", "Parsers"])],
    targets: [
        .target(
            name: "TreeSitter",
            path: "TreeSitter",
            // It includes all the others.
            sources: ["src/lib.c"],
            publicHeadersPath: "include",
            cSettings: settings + [.headerSearchPath("src")]
        ),
        .target(
            name: "Parsers",
            path: "Parsers",
            publicHeadersPath: "include",
            // For the few that don't include their own header by where it is. Fish comes first, since only
            // it needs the version it was made with.
            cSettings: settings + [.headerSearchPath("fish/src"), .headerSearchPath("xml/xml/src")]
        ),
    ],
    cLanguageStandard: .c11
)
