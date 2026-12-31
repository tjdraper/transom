#if os(macOS)
import Foundation

/// The domains that someone has said images can always be loaded from. A project's files can never add one.
nonisolated struct ImageDomains: Equatable {
    private(set) var names: [String] = []

    init(_ written: [String] = []) {
        for name in written {
            add(name)
        }
    }

    /// Whether a server is one of them, or is inside of one, as `img.example.com` is of `example.com`.
    func allows(_ host: String) -> Bool {
        let host = host.lowercased()
        return names.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Takes a domain, or an address that has one. False when it's neither.
    @discardableResult
    mutating func add(_ written: String) -> Bool {
        guard let name = Self.domain(in: written) else {
            return false
        }
        if !names.contains(name) {
            names.append(name)
            names.sort()
        }
        return true
    }

    mutating func remove(_ name: String) {
        names.removeAll { $0 == name }
    }

    static func domain(in written: String) -> String? {
        var text = written.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("*.") {
            text.removeFirst(2)
        }
        guard let host = URL(string: text.contains("://") ? text : "https://" + text)?.host() else {
            return nil
        }
        // One without a dot, such as `com`, would let in far more than anyone means.
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let isValid = labels.count > 1 && labels.allSatisfy { label in
            !label.isEmpty && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
        return isValid ? host : nil
    }
}
#endif
