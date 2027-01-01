#if os(macOS)
import AppKit
import TransomCore

/// Makes menus from the list of commands.
enum MainMenu {
    /// Each command's items in the menu bar. The first is seen, and there's a hidden one for every other
    /// shortcut, since an item can only have one.
    private static var items: [String: [NSMenuItem]] = [:]

    static func install(recentProjects: any NSMenuDelegate, scratchFiles: any NSMenuDelegate) {
        let main = NSMenu()
        for listed in Command.menus {
            let item = NSMenuItem(title: listed.title, action: nil, keyEquivalent: "")
            item.submenu = menu(from: listed, withShortcuts: false)
            main.addItem(item)
        }
        NSApp.servicesMenu = submenu(.services, in: main)
        NSApp.registerServicesMenuSendTypes([.string], returnTypes: [.string])
        submenu(.openRecent, in: main)?.delegate = recentProjects
        submenu(.scratchFiles, in: main)?.delegate = scratchFiles
        submenu(.theme, in: main)?.delegate = ThemeMenu.shared
        submenu(.imageDomains, in: main)?.delegate = ImageDomainMenu.shared
        NSApp.windowsMenu = main.items.first { $0.submenu?.identifier?.rawValue == "window" }?.submenu
        NSApp.helpMenu = main.items.first { $0.submenu?.identifier?.rawValue == "help" }?.submenu
        items = Dictionary(grouping: allItems(in: main).filter { $0.identifier != nil }) {
            $0.identifier?.rawValue ?? ""
        }
        NSApp.mainMenu = main
        shortcutsChanged()
    }

    // MARK: Shortcuts

    /// Makes room for as many shortcuts as each command has now, and shows them.
    static func shortcutsChanged() {
        for command in Command.all {
            guard let shown = items[command.id]?.first, let menu = shown.menu else {
                continue
            }
            for extra in items[command.id]?.dropFirst() ?? [] {
                menu.removeItem(extra)
            }
            let extras = command.shortcuts.dropFirst().map { _ in
                let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
                item.representedObject = command.value
                item.isHidden = true
                item.allowsKeyEquivalentWhenHidden = true
                return item
            }
            for extra in extras {
                menu.insertItem(extra, at: menu.index(of: shown) + 1)
            }
            items[command.id] = [shown] + extras
        }
        showShortcuts(in: .active)
    }

    /// A menu drops a shortcut that two of its items have, so only the one that would work now has it.
    static func showShortcuts(in focus: Command.Focus) {
        let settings = Settings.shared.shortcuts
        // Those that lose theirs come first, so no two ever have the same.
        var given: [(item: NSMenuItem, shortcut: Shortcut)] = []
        for command in Command.all {
            let shortcuts = settings.of(command)
            for (index, item) in (items[command.id] ?? []).enumerated() {
                if shortcuts.indices.contains(index),
                   settings.command(with: shortcuts[index], in: focus)?.id == command.id {
                    given.append((item, shortcuts[index]))
                } else {
                    item.show(nil)
                }
            }
        }
        for (item, shortcut) in given {
            item.show(shortcut)
        }
    }

    /// For a view that's losing the keyboard, before anyone knows what gets it.
    static func focusLeft() {
        showShortcuts(in: .unknown)
        Task { showShortcuts(in: .active) }
    }

    /// The item for a command as it is now: its name, whether it can run, and whether it's on.
    static func currentItem(for command: Command) -> NSMenuItem? {
        items[command.id]?.first
    }

    /// Has every item brought up to date, as opening its menu would.
    static func update() {
        func update(_ menu: NSMenu) {
            menu.update()
            for item in menu.items where item.submenu != nil && item.submenu !== NSApp.servicesMenu {
                item.submenu.map(update)
            }
        }
        NSApp.mainMenu.map(update)
    }

    // MARK: Making menus

    static func contextMenu(of kind: Command.ContextMenu) -> NSMenu {
        let menu = NSMenu()
        fill(menu, withContextMenu: kind)
        return menu
    }

    static func fill(_ menu: NSMenu, withContextMenu kind: Command.ContextMenu) {
        var group: Int?
        for command in Command.all where command.contextMenus.contains(kind) {
            if let group, group != command.group {
                menu.addItem(.separator())
            }
            group = command.group
            menu.addItem(command.menuItem(withShortcut: false))
        }
    }

    static func menu(of submenu: Command.Submenu) -> NSMenu {
        let found = Command.menus.lazy.compactMap { $0.submenu(submenu.rawValue) }.first
        return found.map { menu(from: $0) } ?? NSMenu()
    }

    private static func menu(from listed: CommandMenu, withShortcuts: Bool = true) -> NSMenu {
        let menu = NSMenu(title: listed.title)
        menu.identifier = NSUserInterfaceItemIdentifier(listed.id)
        for group in listed.groups {
            if !menu.items.isEmpty {
                menu.addItem(.separator())
            }
            for entry in group {
                switch entry {
                case let .command(command):
                    menu.addItem(command.menuItem(withShortcut: withShortcuts))
                case let .submenu(inner):
                    let item = NSMenuItem(title: inner.title, action: nil, keyEquivalent: "")
                    item.submenu = Self.menu(from: inner, withShortcuts: withShortcuts)
                    menu.addItem(item)
                }
            }
        }
        return menu
    }

    private static func allItems(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(allItems(in:)) ?? []) }
    }

    private static func submenu(_ submenu: Command.Submenu, in menu: NSMenu) -> NSMenu? {
        allItems(in: menu).lazy.compactMap(\.submenu).first { $0.identifier?.rawValue == submenu.rawValue }
    }
}

extension Command.Focus {
    static var active: Command.Focus {
        guard let window = NSApp.keyWindow else {
            return .unknown
        }
        let canvas = window.firstResponder as? EditorCanvas ?? (window.firstResponder as? MarkdownEditingView)?.canvas
        if let canvas {
            return .editor(canvas.document.language())
        }
        if window.firstResponder is FileTreeOutline {
            return .tree
        }
        return (window.windowController as? EditorWindowController)?.front?.zoomable == nil ? .unknown : .viewer
    }
}
#endif
