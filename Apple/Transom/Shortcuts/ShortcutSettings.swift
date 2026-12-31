#if os(macOS)
import AppKit

/// Every command's shortcuts: the list's own, apart from those that were changed.
struct ShortcutSettings {
    /// What was changed, by the command's ID. An empty list is a command whose shortcuts were taken away.
    private(set) var changed: [String: [Shortcut]] = [:]
    private var holders: [Shortcut: [Command]] = [:]

    init() {
        findHolders()
    }

    /// From the file. A shortcut that isn't one is left out, and a command this version doesn't have means
    /// nothing here.
    init(_ values: [String: Any]) {
        for (id, value) in values {
            guard let command = Command.withID(id), let texts = value as? [String] else {
                continue
            }
            let shortcuts = Self.apart(texts.compactMap { Shortcut($0) })
            changed[id] = shortcuts == command.standardShortcuts ? nil : shortcuts
        }
        findHolders()
    }

    func of(_ command: Command) -> [Shortcut] {
        changed[command.id] ?? command.standardShortcuts
    }

    func isChanged(_ command: Command) -> Bool {
        changed[command.id] != nil
    }

    /// Gives a command other shortcuts, or its own again.
    mutating func change(_ command: Command, to shortcuts: [Shortcut]?) {
        let shortcuts = shortcuts.map(Self.apart)
        changed[command.id] = shortcuts == command.standardShortcuts ? nil : shortcuts
        findHolders()
    }

    private static func apart(_ shortcuts: [Shortcut]) -> [Shortcut] {
        shortcuts.reduce(into: []) { found, next in
            if !found.contains(next) {
                found.append(next)
            }
        }
    }

    private mutating func findHolders() {
        holders = [:]
        for command in Command.all {
            for shortcut in of(command) {
                holders[shortcut, default: []].append(command)
            }
        }
    }

    // MARK: Who has a shortcut

    func commands(with shortcut: Shortcut) -> [Command] {
        holders[shortcut] ?? []
    }

    /// The other commands with a shortcut that work where this one does.
    func conflicts(of command: Command, over shortcut: Shortcut) -> [Command] {
        commands(with: shortcut).filter { $0.id != command.id && $0.canMeet(command) }
    }

    func hasConflict(_ command: Command) -> Bool {
        of(command).contains { !conflicts(of: command, over: $0).isEmpty }
    }

    /// The one command a shortcut runs, given where the keyboard is.
    func command(with shortcut: Shortcut, in focus: Command.Focus) -> Command? {
        Self.command(among: commands(with: shortcut), in: focus)
    }

    static func command(among commands: [Command], in focus: Command.Focus) -> Command? {
        guard commands.count > 1 else {
            return commands.first
        }
        let commands = commands.filter { $0.isFor(focus.language) }
        // The editor's own are the only ones that can't be meant when the keyboard is somewhere unknown.
        return commands.first { $0.place != nil && $0.place == focus.place } ?? commands.first { $0.place == nil }
            ?? commands.first { $0.place != .editor }
    }

    func shortcut(pressed event: NSEvent) -> Shortcut? {
        if let shortcut = Shortcut(pressed: event), holders[shortcut] != nil {
            return shortcut
        }
        return holders.keys.first { $0.matches(event) }
    }
}
#endif
