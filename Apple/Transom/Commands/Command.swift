#if os(macOS)
import AppKit

/// One thing the app can do. The menus, the tree's own menu, and the status bar's are all made from
/// `Command.all`.
struct Command {
    enum Place: CaseIterable {
        case app, file, edit, view, navigate, window, help
    }

    enum Submenu: Hashable {
        case openRecent, showFileTab, language, indentation, encoding, rereadAs, lineEndings
    }

    enum ContextMenu {
        case fileTree, editor, fileTab
    }

    struct Shortcut {
        let key: String
        let modifiers: NSEvent.ModifierFlags

        init(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) {
            self.key = key
            self.modifiers = modifiers
        }
    }

    let id: String
    let title: String
    let place: Place
    let action: Selector
    var shortcut: Shortcut?
    var submenu: Submenu?
    /// Which of several choices this is, for commands that share an action.
    var value: String?
    /// Whether a line comes before it in its menu.
    var startsGroup = false
    var contextMenus: Set<ContextMenu> = []

    static func withID(_ id: String) -> Command? {
        all.first { $0.id == id }
    }

    func menuItem(withShortcut: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        if withShortcut, let shortcut {
            item.keyEquivalent = shortcut.key
            item.keyEquivalentModifierMask = shortcut.modifiers
        }
        item.representedObject = value
        item.identifier = NSUserInterfaceItemIdentifier(id)
        return item
    }
}

extension Command.Submenu {
    var title: String {
        switch self {
        case .openRecent: String(localized: "Open Recent")
        case .showFileTab: String(localized: "Show File Tab")
        case .language: String(localized: "Language")
        case .indentation: String(localized: "Indentation")
        case .encoding: String(localized: "Save with Encoding")
        case .rereadAs: String(localized: "Read Again with Encoding")
        case .lineEndings: String(localized: "Line Endings")
        }
    }
}
#endif
