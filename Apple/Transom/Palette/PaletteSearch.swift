#if os(macOS)
import CxxStdlib
import Foundation
import TransomCore

/// A command as the palette shows it, at the moment it was opened.
struct PaletteEntry: Identifiable {
    let command: Command
    let name: String
    let isEnabled: Bool
    let isOn: Bool

    var id: String {
        command.id
    }

    /// A choice in a menu inside another says what it's a choice of, since “Always” alone could be anything.
    init(_ command: Command, title: String, isEnabled: Bool = true, isOn: Bool = false) {
        self.command = command
        self.isEnabled = isEnabled
        self.isOn = isOn
        if command.value != nil, command.menus.count > 1, let choiceOf = command.menus.last {
            name = "\(choiceOf): \(title)"
        } else {
            name = title
        }
    }
}

struct PaletteMatch: Identifiable {
    let entry: PaletteEntry
    /// The name, in the parts that were typed and those between them.
    let parts: [(text: String, isTyped: Bool)]

    var id: String {
        entry.id
    }
}

/// What the palette lists for what's typed.
enum PaletteSearch {
    /// The most a command gains from having been used lately. A whole name that was typed gains more.
    private static let headStart: Int64 = 20

    /// The best match first, and then in the menus' order. What can't run now comes last.
    static func matches(for typed: String, in entries: [PaletteEntry], recent: [String]) -> [PaletteMatch] {
        let query = transom.NameQuery(std.string(typed))
        let headStarts = Dictionary(
            recent.enumerated().map { ($1, max(headStart - Int64($0), 1)) }, uniquingKeysWith: max
        )
        // Sorting keeps the order of what's as good.
        return entries.compactMap { entry -> (match: PaletteMatch, score: Int64)? in
            let match = query.match(std.string(entry.name))
            guard match.isMatch() else {
                return nil
            }
            let shown = PaletteMatch(entry: entry, parts: parts(of: entry.name, match))
            return (shown, match.score() + (headStarts[entry.id] ?? 0))
        }.sorted { one, other in
            one.match.entry.isEnabled == other.match.entry.isEnabled
                ? one.score > other.score : one.match.entry.isEnabled
        }.map(\.match)
    }

    private static func parts(of name: String, _ match: transom.NameMatch) -> [(text: String, isTyped: Bool)] {
        var parts: [(text: String, isTyped: Bool)] = []
        let bytes = Array(name.utf8)
        func add(_ start: Int, _ end: Int, isTyped: Bool) {
            if start < end {
                parts.append((String(bytes: bytes[start ..< end], encoding: .utf8) ?? "", isTyped))
            }
        }
        var end = 0
        for index in 0 ..< match.partCount() {
            let part = match.part(index)
            add(end, Int(part.start.value), isTyped: false)
            add(Int(part.start.value), Int(part.end.value), isTyped: true)
            end = Int(part.end.value)
        }
        add(end, bytes.count, isTyped: false)
        return parts
    }
}

/// The commands that were run from the palette, the latest first. They stay on this device.
struct RecentCommands {
    private static let key = "recentCommands"
    private static let most = 20

    let defaults: UserDefaults

    var ids: [String] {
        defaults.stringArray(forKey: Self.key) ?? []
    }

    func add(_ id: String) {
        defaults.set(Array(([id] + ids.filter { $0 != id }).prefix(Self.most)), forKey: Self.key)
    }
}
#endif
