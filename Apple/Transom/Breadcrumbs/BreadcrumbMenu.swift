#if os(macOS)
import AppKit
import TransomKit

/// A list of a folder, whose own folders open further. It has the tree's data where the tree has it, and asks
/// for the rest as each folder is opened.
final class BreadcrumbMenu: NSObject {
    private let folders: ProjectFolders
    private let root: TreeItem
    /// The file's own path, whose parts are ticked.
    private let path: Set<String>
    private let choose: (String) -> Void
    private var menus: [ObjectIdentifier: NSMenu] = [:]
    private var opened: [ObjectIdentifier: TreeItem] = [:]

    init(of folder: String, in workspace: Workspace, onPath path: Set<String>, choose: @escaping (String) -> Void) {
        if let project = workspace.openProject, let known = project.folders.known(at: folder) {
            folders = project.folders
            root = known
        } else {
            // Not listed yet, or outside the project.
            root = TreeItem(rootPath: folder, name: folder.lastPathComponent)
            folders = ProjectFolders(root: root, runner: workspace.runner)
        }
        self.path = path
        self.choose = choose
        super.init()
        folders.add(self)
    }

    func popUp(from view: NSView) {
        menu(of: root).popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.maxY + 4), in: view)
    }

    private func menu(of folder: TreeItem) -> NSMenu {
        if let menu = menus[ObjectIdentifier(folder)] {
            return menu
        }
        let menu = NSMenu(title: folder.name)
        menu.autoenablesItems = false
        menu.delegate = self
        menus[ObjectIdentifier(folder)] = menu
        return menu
    }

    private func folder(of menu: NSMenu) -> TreeItem? {
        if menus[ObjectIdentifier(root)] === menu {
            return root
        }
        return menu.supermenu?.items.first { $0.submenu === menu }?.representedObject as? TreeItem
    }

    private func fill(_ menu: NSMenu, with folder: TreeItem) {
        menu.removeAllItems()
        for item in folder.children ?? [] {
            menu.addItem(self.item(for: item))
        }
        if menu.items.isEmpty {
            say(
                folder.failure.map { FailureText.text(for: $0) }
                    ?? (folder.children == nil ? String(localized: "Loading…") : String(localized: "Empty")),
                in: menu
            )
        }
    }

    private func say(_ text: String, in menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false
    }

    private func item(for item: TreeItem) -> NSMenuItem {
        let shown = NSMenuItem(title: item.name, action: #selector(chosen(_:)), keyEquivalent: "")
        shown.target = self
        shown.representedObject = item
        shown.image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)
        shown.state = path.contains(item.path) ? .on : .off
        shown.isEnabled = item.isUsable
        if item.isIgnored {
            let dimmed: [NSAttributedString.Key: Any] = [
                .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.menuFont(ofSize: 0),
            ]
            shown.attributedTitle = NSAttributedString(string: item.name, attributes: dimmed)
        }
        if item.isFolder, item.isUsable {
            shown.submenu = menu(of: item)
        }
        return shown
    }

    @objc private func chosen(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? TreeItem, !item.isFolder {
            choose(item.path)
        }
    }
}

extension BreadcrumbMenu: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if let folder = folder(of: menu) {
            fill(menu, with: folder)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard let folder = folder(of: menu) else {
            return
        }
        opened[ObjectIdentifier(folder)] = folder
        Task {
            await folders.follow(folder)
            if opened[ObjectIdentifier(folder)] == nil {
                // Closed before the runner had answered.
                folders.unfollow(folder)
            } else if folder.children == nil {
                say(String(localized: "This folder can’t be listed now."), in: menu)
            }
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        if let folder = folder(of: menu) {
            opened[ObjectIdentifier(folder)] = nil
            folders.unfollow(folder)
        }
    }
}

extension BreadcrumbMenu: FolderDisplay {
    func folderChanged(_ folder: TreeItem, from _: [TreeItem]) {
        if opened[ObjectIdentifier(folder)] != nil, let menu = menus[ObjectIdentifier(folder)] {
            fill(menu, with: folder)
        }
    }

    func isExpanded(_ folder: TreeItem) -> Bool {
        opened[ObjectIdentifier(folder)] != nil
    }
}
#endif
