#if os(macOS)
import Foundation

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

    /// The names that start with what's typed, and then those that only hold it. Hidden ones wait for a
    /// `.` to be typed.
    func suggestions(from names: [String]) -> [String] {
        let shown = names.filter { name.hasPrefix(".") || !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !name.isEmpty else {
            return shown
        }
        let starting = shown.filter {
            $0.range(of: name, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
        }
        return starting + shown.filter { !starting.contains($0) && $0.localizedStandardContains(name) }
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
