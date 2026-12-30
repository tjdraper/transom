#if os(macOS)
import CxxStdlib
import Foundation
import TransomCore

/// A path while it's being typed: the folder up to its last `/`, whose folders are listed, and the start
/// of a name in it, which filters them.
struct TypedPath: Equatable {
    /// Ends with a `/`. Empty until there is one.
    let folder: String
    let name: String

    init(_ typed: String) {
        if typed == "~" {
            folder = "~/"
            name = ""
        } else if let slash = typed.lastIndex(of: "/") {
            folder = String(typed[...slash])
            name = String(typed[typed.index(after: slash)...])
        } else {
            folder = ""
            name = typed
        }
    }

    func suggestions(from names: [String]) -> [String] {
        Self.suggestions(for: name, from: names)
    }

    /// The names that have the typed letters in order, the best match first. Hidden ones wait for a `.` to be typed.
    static func suggestions(for name: String, from names: [String]) -> [String] {
        let shown = names.filter { name.hasPrefix(".") || !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !name.isEmpty else {
            return shown
        }
        // An accent needn't be typed, which the core's matching doesn't know of.
        func plain(_ text: String) -> std.string {
            std.string(text.folding(options: .diacriticInsensitive, locale: nil))
        }
        let query = transom.NameQuery(plain(name))
        // Sorting keeps the order of what's as good.
        return shown.map { ($0, query.match(plain($0))) }.filter { $0.1.isMatch() }
            .sorted { $0.1.score() > $1.1.score() }.map(\.0)
    }

    /// The folder above, once nothing is typed after the last `/`.
    func parentFolder(home: String?) -> String? {
        let full = Self.expanded(folder, home: home)
        guard name.isEmpty, full.hasPrefix("/"), full != "/", let slash = full.dropLast().lastIndex(of: "/") else {
            return nil
        }
        return String(full[...slash])
    }

    /// The runner takes only whole paths, and `~` is its own computer's home folder.
    static func expanded(_ path: String, home: String?) -> String {
        guard let home, path == "~" || path.hasPrefix("~/") else {
            return path
        }
        return home + path.dropFirst()
    }

    /// The whole path of the folder it names, without a `/` at the end.
    static func chosen(_ typed: String, home: String?) -> String {
        let path = expanded(typed.trimmingCharacters(in: .whitespaces), home: home)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
#endif
