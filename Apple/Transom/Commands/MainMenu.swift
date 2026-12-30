#if os(macOS)
import AppKit

/// Makes menus from the list of commands.
enum MainMenu {
    static func install(recentProjects: any NSMenuDelegate) {
        let main = NSMenu()
        for place in Command.Place.allCases {
            let menu = NSMenu(title: place.title)
            fill(menu, with: Command.all.filter { $0.place == place })
            let item = NSMenuItem(title: place.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
            switch place {
            case .app: addServices(to: menu)
            case .file: addRecentProjects(to: menu, delegate: recentProjects)
            case .window: NSApp.windowsMenu = menu
            case .help: NSApp.helpMenu = menu
            case .edit, .selection, .view, .navigate, .code: break
            }
        }
        NSApp.mainMenu = main
        showSharedShortcuts(inEditor: false)
    }

    /// A menu drops a shortcut that two of its items have, so only the one that would work now has it.
    static func showSharedShortcuts(inEditor isEditing: Bool) {
        for command in EditorShortcuts.shared {
            let isShown = EditorShortcuts.belongsToEditor(command) == isEditing
            if let item = item(for: command, in: NSApp.mainMenu), let shortcut = command.shortcut {
                item.keyEquivalent = isShown ? shortcut.key : ""
                item.keyEquivalentModifierMask = shortcut.modifiers
            }
        }
    }

    private static func item(for command: Command, in menu: NSMenu?) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.identifier?.rawValue == command.id {
                return item
            }
            if let found = self.item(for: command, in: item.submenu) {
                return found
            }
        }
        return nil
    }

    static func contextMenu(of kind: Command.ContextMenu) -> NSMenu {
        let menu = NSMenu()
        fill(menu, withContextMenu: kind)
        return menu
    }

    static func fill(_ menu: NSMenu, withContextMenu kind: Command.ContextMenu) {
        // Groups stay apart here when the command that starts one isn't in this menu.
        var isGroupStarting = false
        for command in Command.all {
            isGroupStarting = isGroupStarting || command.startsGroup
            guard command.contextMenus.contains(kind) else {
                continue
            }
            if isGroupStarting, !menu.items.isEmpty {
                menu.addItem(.separator())
            }
            isGroupStarting = false
            menu.addItem(command.menuItem(withShortcut: false))
        }
    }

    static func menu(of submenu: Command.Submenu) -> NSMenu {
        let menu = NSMenu(title: submenu.title)
        for command in Command.all where command.submenu == submenu {
            if command.startsGroup, !menu.items.isEmpty {
                menu.addItem(.separator())
            }
            menu.addItem(command.menuItem())
        }
        return menu
    }

    private static func fill(_ menu: NSMenu, with commands: [Command]) {
        var submenus: Set<Command.Submenu> = []
        for command in commands {
            if let submenu = command.submenu {
                if submenus.insert(submenu).inserted {
                    if command.startsGroup {
                        menu.addItem(.separator())
                    }
                    add(submenu, to: menu, at: menu.items.count)
                }
                continue
            }
            if command.startsGroup {
                menu.addItem(.separator())
            }
            menu.addItem(command.menuItem())
        }
    }

    private static func add(_ submenu: Command.Submenu, to menu: NSMenu, at index: Int) {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = Self.menu(of: submenu)
        menu.insertItem(item, at: index)
    }

    private static func addServices(to menu: NSMenu) {
        let services = NSMenu(title: String(localized: "Services"))
        let item = NSMenuItem(title: services.title, action: nil, keyEquivalent: "")
        item.submenu = services
        menu.insertItem(.separator(), at: 1)
        menu.insertItem(item, at: 2)
        NSApp.servicesMenu = services
        NSApp.registerServicesMenuSendTypes([.string], returnTypes: [.string])
    }

    private static func addRecentProjects(to menu: NSMenu, delegate: any NSMenuDelegate) {
        let open = #selector(AppDelegate.openFolder(_:))
        guard let index = menu.items.firstIndex(where: { $0.action == open }) else {
            return
        }
        add(.openRecent, to: menu, at: index + 1)
        menu.items[index + 1].submenu?.delegate = delegate
    }
}

private extension Command.Place {
    var title: String {
        switch self {
        case .app: "Transom"
        case .file: String(localized: "File")
        case .edit: String(localized: "Edit")
        case .selection: String(localized: "Selection")
        case .view: String(localized: "View")
        case .navigate: String(localized: "Go")
        case .code: String(localized: "Code")
        case .window: String(localized: "Window")
        case .help: String(localized: "Help")
        }
    }
}
#endif
