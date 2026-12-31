#if os(macOS)
import AppKit

/// Where a link in a Markdown file leads. A file can name anything, so only what's expected is ever opened.
nonisolated enum MarkdownLink: Equatable {
    /// A name in the same file.
    case here(String)
    /// A file in the project, with a name or a line in it.
    case file(String, String?)
    /// Opened by another app.
    case elsewhere(URL)
    /// It leads out of the project, or to an app that isn't a browser or for mail.
    case refused

    private static let schemes: Set<String> = ["http", "https", "mailto"]

    /// `root` is the folder that a link can't leave, which is the project's.
    init(_ address: String, inFile path: String, root: String?) {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.hasPrefix("#") {
            let name = String(address.dropFirst())
            self = .here(name.removingPercentEncoding ?? name)
            return
        }
        // One that starts with two slashes is on another server.
        if address.hasPrefix("//") {
            self = URL(string: "https:" + address).map { .elsewhere($0) } ?? .refused
            return
        }
        if let scheme = Self.scheme(of: address) {
            guard Self.schemes.contains(scheme), let url = URL(string: address),
                  scheme == "mailto" || url.host()?.isEmpty == false else {
                self = .refused
                return
            }
            self = .elsewhere(url)
            return
        }
        let parts = address.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let name = parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : nil
        guard let file = Self.path(parts[0], from: path, root: root) else {
            self = .refused
            return
        }
        self = .file(file, name)
    }

    private static func scheme(of address: String) -> String? {
        guard let colon = address.firstIndex(of: ":"), colon != address.startIndex else {
            return nil
        }
        let scheme = address[..<colon]
        guard scheme.first?.isLetter == true,
              scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }) else {
            return nil
        }
        return scheme.lowercased()
    }

    /// The path that one written in a file stands for. It starts at the project when it starts with a slash, as on
    /// GitHub. Nil when it leaves `root`.
    static func path(_ written: String, from file: String, root: String?) -> String? {
        let address = written.prefix { $0 != "?" }
        let relative = String(address).removingPercentEncoding ?? String(address)
        guard !relative.isEmpty, !relative.contains("\0") else {
            return nil
        }
        let folder = (file as NSString).deletingLastPathComponent
        let top = root ?? folder
        var parts = relative.hasPrefix("/") ? [] : folder.split(separator: "/").map(String.init)
        let rootParts = top.split(separator: "/").map(String.init)
        if relative.hasPrefix("/") {
            parts = rootParts
        }
        for part in relative.split(separator: "/") {
            switch part {
            case ".": break
            case "..":
                guard !parts.isEmpty else {
                    return nil
                }
                parts.removeLast()
            default: parts.append(String(part))
            }
        }
        guard parts.starts(with: rootParts) else {
            return nil
        }
        return "/" + parts.joined(separator: "/")
    }

    /// The line that a name such as `L20` or `L20-L30` is about, counted from 0.
    static func line(_ name: String) -> Int64? {
        guard let match = name.wholeMatch(of: /L(\d{1,9})(?:C\d+)?(?:-L?\d+(?:C\d+)?)?/),
              let line = Int64(match.1) else {
            return nil
        }
        return max(line - 1, 0)
    }
}
#endif
