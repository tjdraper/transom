#if os(macOS)
import AppKit

/// Keys that run a command, written as `Commands/README.md` says.
struct Shortcut: Hashable {
    /// The key as a menu has it: what it types without a modifier, or the character that stands for it.
    let key: String
    let modifiers: NSEvent.ModifierFlags

    static func == (one: Shortcut, other: Shortcut) -> Bool {
        one.key == other.key && one.modifiers == other.modifiers
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(modifiers.rawValue)
    }

    private struct Modifier {
        let name: String
        let symbol: String
        let flag: NSEvent.ModifierFlags
    }

    private static let allModifiers = [
        Modifier(name: "ctrl", symbol: "⌃", flag: .control), Modifier(name: "alt", symbol: "⌥", flag: .option),
        Modifier(name: "shift", symbol: "⇧", flag: .shift), Modifier(name: "cmd", symbol: "⌘", flag: .command),
    ]

    private static let anyModifier: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    private struct Named {
        let name: String
        let character: String
        let symbol: String
    }

    private static let named = [
        Named(name: "up", character: "\u{F700}", symbol: "↑"),
        Named(name: "down", character: "\u{F701}", symbol: "↓"),
        Named(name: "left", character: "\u{F702}", symbol: "←"),
        Named(name: "right", character: "\u{F703}", symbol: "→"),
        Named(name: "home", character: "\u{F729}", symbol: "↖"),
        Named(name: "end", character: "\u{F72B}", symbol: "↘"),
        Named(name: "pageup", character: "\u{F72C}", symbol: "⇞"),
        Named(name: "pagedown", character: "\u{F72D}", symbol: "⇟"),
        Named(name: "return", character: "\r", symbol: "↩"),
        Named(name: "tab", character: "\t", symbol: "⇥"),
        Named(name: "space", character: " ", symbol: String(localized: "Space")),
        Named(name: "escape", character: "\u{1B}", symbol: "⎋"),
        Named(name: "delete", character: "\u{8}", symbol: "⌫"),
        Named(name: "forwarddelete", character: "\u{F728}", symbol: "⌦"),
        Named(name: "plus", character: "+", symbol: "+"),
    ] + (1 ... 20).map { number in
        let character = Unicode.Scalar(UInt32(NSF1FunctionKey + number - 1)).map { String($0) } ?? ""
        return Named(name: "f\(number)", character: character, symbol: "F\(number)")
    }

    private static let functionKeys = Set(named.filter { $0.symbol.hasPrefix("F") }.map(\.character))

    /// Nothing for keys that have to go on doing what they do without a command.
    init?(key: String, modifiers: NSEvent.ModifierFlags) {
        let modifiers = modifiers.intersection(Self.anyModifier)
        let isTypedOtherwise = !modifiers.isDisjoint(with: [.control, .option, .command])
            || Self.functionKeys.contains(key) || (modifiers == .shift && ["\r", "\t"].contains(key))
        let isKnown = !Self.isFunction(key) || Self.named.contains { $0.character == key }
        guard key.count == 1, isKnown, isTypedOtherwise else {
            return nil
        }
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    init?(_ text: String) {
        var parts = text.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let last = parts.popLast() else {
            return nil
        }
        var modifiers: NSEvent.ModifierFlags = []
        for part in parts {
            guard let known = Self.allModifiers.first(where: { $0.name == part }) else {
                return nil
            }
            modifiers.insert(known.flag)
        }
        self.init(key: Self.named.first { $0.name == last }?.character ?? last, modifiers: modifiers)
    }

    /// The keys that were pressed, or nothing when they can't be a shortcut.
    init?(pressed event: NSEvent) {
        guard let key = Self.keys(of: event).first else {
            return nil
        }
        self.init(key: key, modifiers: event.modifierFlags)
    }

    /// The key as a menu has it, by itself, and then with what Shift makes of it.
    private static func keys(of event: NSEvent) -> [String] {
        // Without its modifiers, macOS gives such a key the code an old terminal would, and the same one for
        // every function key.
        if let typed = event.charactersIgnoringModifiers, isFunction(typed) {
            return [typed]
        }
        return [event.characters(byApplyingModifiers: []), event.charactersIgnoringModifiers]
            .compactMap(\.self).map(menuKey)
    }

    /// Whether it's one of the characters that AppKit has for the keys that type nothing.
    private static func isFunction(_ key: String) -> Bool {
        key.unicodeScalars.first.map { (0xF700 ... 0xF8FF).contains($0.value) } ?? false
    }

    /// What a menu calls a key that sends something else.
    private static func menuKey(_ typed: String) -> String {
        switch typed {
        case "\u{7F}": "\u{8}"
        case "\u{19}": "\t"
        case "\u{3}": "\r"
        default: typed
        }
    }

    /// As it's written in a file.
    var text: String {
        let key = Self.named.first { $0.character == self.key }?.name ?? self.key
        return (Self.allModifiers.filter { modifiers.contains($0.flag) }.map(\.name) + [key]).joined(separator: "+")
    }

    /// As menus show it.
    var symbols: String {
        Self.symbols(of: modifiers)
            + (Self.named.first { $0.character == key }?.symbol ?? key.uppercased())
    }

    static func symbols(of modifiers: NSEvent.ModifierFlags) -> String {
        allModifiers.filter { modifiers.contains($0.flag) }.map(\.symbol).joined()
    }

    /// By the key itself, whatever Shift or Option would make it type.
    func matches(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(Self.anyModifier) == modifiers else {
            return false
        }
        return Self.keys(of: event).contains { $0.lowercased() == key }
    }

    /// Whether the text system would type something for it, such as ® for ⌥R.
    var typesText: Bool {
        modifiers.contains(.option) && modifiers.isDisjoint(with: [.control, .command])
            && !Self.named.contains { $0.character == key && $0.name != "space" && $0.name != "plus" }
    }
}
#endif
