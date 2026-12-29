#if os(macOS)
import CxxStdlib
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

extension transom.Language {
    /// Goes by the file's name, or the program its first line names.
    init(ofFileAt path: String, _ document: transom.Document) {
        self = .ofFile(std.string(path.lastPathComponent), document.firstLine())
    }

    var title: String {
        isPlainText() ? String(localized: "Plain Text") : String(name())
    }

    /// By name, after plain text.
    static let all: [transom.Language] = [transom.Language()] + (0 ..< count()).map(at)
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
}
#endif
