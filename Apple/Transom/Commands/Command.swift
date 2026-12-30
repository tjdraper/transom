#if os(macOS)
import AppKit

/// One thing the app can do. The menus, the tree's own menu, and the status bar's are all made from
/// `Command.all`.
struct Command {
    enum Place: CaseIterable {
        case app, file, edit, selection, view, navigate, code, window, help
    }

    enum Submenu: Hashable {
        case openRecent, showFileTab, language, indentation, encoding, rereadAs, lineEndings
        case find, folding, invisibles, picture, preview
    }

    enum ContextMenu {
        case fileTree, editor, fileTab
    }

    struct Shortcut: Equatable {
        let key: String
        let modifiers: NSEvent.ModifierFlags

        init(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) {
            self.key = key
            self.modifiers = modifiers
        }

        /// By the key itself, whatever Shift or Option would make it type.
        func matches(_ event: NSEvent) -> Bool {
            guard event.modifierFlags.intersection([.command, .option, .shift, .control]) == modifiers else {
                return false
            }
            // What a menu calls Delete isn't what the key sends.
            let typed = [event.characters(byApplyingModifiers: []), event.charactersIgnoringModifiers]
            return typed.contains { $0?.replacingOccurrences(of: "\u{7F}", with: "\u{8}").lowercased() == key }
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
        case .find: String(localized: "Find")
        case .folding: String(localized: "Folding")
        case .picture: String(localized: "Zoom")
        case .preview: String(localized: "Preview")
        case .invisibles: String(localized: "Tabs, Spaces, and Returns")
        }
    }
}
#endif
