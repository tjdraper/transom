#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// One thing the app can do. The menus, the palette, the tree's own menu, and the status bar's are all made
/// from `Command.all`.
struct Command {
    enum Submenu: String {
        case services, openRecent, scratchFiles, showFileTab, language, indentation, encoding, rereadAs, lineEndings
        case find, folding, invisibles, picture, preview, conflict, font, theme, imageDomains
    }

    enum ContextMenu: String, Decodable {
        case fileTree, editor, fileTab
    }

    /// The only place a command works, when it has one.
    enum Place: String, Decodable {
        case editor, tree, viewer
    }

    /// The languages a command is for, when it isn't for all of them.
    enum Languages: Equatable {
        case only(String), allBut(String)

        func contains(_ language: String?) -> Bool {
            switch self {
            case let .only(one): one == language
            case let .allBut(one): one != language
            }
        }
    }

    /// Where the keyboard is, and the language of the text that's there.
    struct Focus {
        var place: Place?
        var language: String?

        static let tree = Focus(place: .tree)
        static let viewer = Focus(place: .viewer)
        static let unknown = Focus()

        static func editor(_ language: transom.Language) -> Focus {
            Focus(place: .editor, language: String(language.id()))
        }
    }

    var id: String
    var title: String
    let action: Selector
    /// The names of the menus it's in, from the menu bar's inward.
    let menus: [String]
    /// Which of several choices this is, for commands that share an action.
    var value: String?
    var place: Place?
    var languages: Languages?
    /// Its shortcuts when nobody has changed them. The first is shown in menus.
    var standardShortcuts: [Shortcut] = []
    var contextMenus: Set<ContextMenu> = []
    /// Which group of its menu it's in, counted over the whole list.
    var group = 0

    static func withID(_ id: String) -> Command? {
        byID[id]
    }

    private static let byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }

    var shortcuts: [Shortcut] {
        Settings.shared.shortcuts.of(self)
    }

    /// Whether there's anywhere that both would work.
    func canMeet(_ other: Command) -> Bool {
        guard place == nil || other.place == nil || place == other.place else {
            return false
        }
        return switch (languages, other.languages) {
        case let (.only(one)?, rule?), let (rule?, .only(one)?): rule.contains(one)
        default: true
        }
    }

    func isFor(_ language: String?) -> Bool {
        languages?.contains(language) ?? true
    }

    func menuItem(withShortcut: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        if withShortcut {
            item.show(shortcuts.first)
        }
        item.representedObject = value
        item.identifier = NSUserInterfaceItemIdentifier(id)
        return item
    }
}

extension NSMenuItem {
    func show(_ shortcut: Shortcut?) {
        let key = shortcut?.key ?? ""
        if keyEquivalent != key || (shortcut != nil && keyEquivalentModifierMask != shortcut?.modifiers) {
            keyEquivalent = key
            keyEquivalentModifierMask = shortcut?.modifiers ?? []
        }
    }
}
#endif
