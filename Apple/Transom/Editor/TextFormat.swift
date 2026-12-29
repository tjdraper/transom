#if os(macOS)
import Foundation
import TransomCore

/// A file's encodings, as the protocol names them.
enum EncodingName: String, CaseIterable {
    case utf8 = "utf-8"
    case utf8WithMark = "utf-8-bom"
    case utf16LittleEndian = "utf-16le"
    case utf16BigEndian = "utf-16be"
    case latin1 = "latin-1"

    var title: String {
        switch self {
        case .utf8: "UTF-8"
        case .utf8WithMark: String(localized: "UTF-8 with BOM")
        case .utf16LittleEndian: "UTF-16 LE"
        case .utf16BigEndian: "UTF-16 BE"
        case .latin1: "Latin-1"
        }
    }
}

enum LineEndingName: String, CaseIterable {
    case unix = "lf"
    case windows = "crlf"

    init(_ ending: transom.LineEnding) {
        self = ending == .CrLf ? .windows : .unix
    }

    var ending: transom.LineEnding {
        self == .windows ? .CrLf : .Lf
    }

    var title: String {
        self == .windows ? "CRLF" : "LF"
    }

    var longTitle: String {
        self == .windows ? String(localized: "Windows (CRLF)") : String(localized: "Unix and macOS (LF)")
    }
}

/// What a file's language is called, going by its name. C3 replaces this with the language modules.
enum LanguageName {
    static func name(for path: String) -> String {
        let name = path.lastPathComponent
        if let known = byName[name.lowercased()] {
            return known
        }
        if name.hasPrefix(".env") {
            return "Env"
        }
        return byExtension[(name as NSString).pathExtension.lowercased()] ?? String(localized: "Plain Text")
    }

    private static let byName = [
        "dockerfile": "Dockerfile", "cmakelists.txt": "CMake", ".bashrc": "Bash", ".zshrc": "Zsh",
        ".editorconfig": "INI", ".gitconfig": "INI",
    ]

    private static let byExtension = [
        "js": "JavaScript", "mjs": "JavaScript", "cjs": "JavaScript", "jsx": "JSX", "ts": "TypeScript",
        "mts": "TypeScript", "cts": "TypeScript", "tsx": "TSX", "html": "HTML", "htm": "HTML", "css": "CSS",
        "pcss": "PostCSS", "scss": "SCSS", "less": "Less", "php": "PHP", "phtml": "PHP", "twig": "Twig",
        "swift": "Swift", "m": "Objective-C", "mm": "Objective-C", "go": "Go", "c": "C", "h": "C", "cpp": "C++",
        "cc": "C++", "cxx": "C++", "hpp": "C++", "qml": "QML", "cmake": "CMake", "sh": "Shell", "bash": "Bash",
        "zsh": "Zsh", "fish": "Fish", "py": "Python", "json": "JSON", "yml": "YAML", "yaml": "YAML", "toml": "TOML",
        "xml": "XML", "plist": "XML", "svg": "XML", "ini": "INI", "conf": "INI", "sql": "SQL", "md": "Markdown",
    ]
}
#endif
