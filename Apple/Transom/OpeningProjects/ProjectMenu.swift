#if os(macOS)
import AppKit
import TransomKit

/// The menu under the project's name in the toolbar: the projects that are open, those that were
/// lately, and a choice of a tab or a window for them.
final class ProjectMenu: NSObject, NSMenuDelegate {
    private static let longest = 10

    let menu = NSMenu()

    override init() {
        super.init()
        menu.delegate = self
    }

    private var runners: [Runner] {
        (NSApp.delegate as? AppDelegate)?.runners.all ?? []
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = ProjectWindows.shared.projects.map { RunnerProject(runner: $0.runner, project: $0.project) }
        let openIDs = Set(open.map(\.id))
        let recent = RunnerProject.recent(on: runners).filter { !openIDs.contains($0.id) }.prefix(Self.longest)
        // The menu's first item stands for the button itself.
        menu.addItem(NSMenuItem())
        menu.addItem(.sectionHeader(title: String(localized: "Open Projects")))
        let front = ProjectWindows.shared.front?.project
        for entry in open {
            let item = item(for: entry, .asPreferred)
            item.state = front?.runner === entry.runner && front?.project.id == entry.project.id ? .on : .off
            menu.addItem(item)
        }
        if !recent.isEmpty {
            menu.addItem(.sectionHeader(title: String(localized: "Recent Projects")))
            recent.forEach { menu.addItem(item(for: $0, .asPreferred)) }
        }
        menu.addItem(.separator())
        addSubmenu(String(localized: "Open in New Tab"), of: Array(recent), .tab, choosing: "openProjectInTab")
        addSubmenu(String(localized: "Open in New Window"), of: Array(recent), .window, choosing: "openProjectInWindow")
        if let choose = Command.withID("openFolder") {
            menu.addItem(choose.menuItem())
        }
    }

    private func addSubmenu(
        _ title: String, of projects: [RunnerProject], _ placement: ProjectPlacement, choosing command: String
    ) {
        let submenu = NSMenu(title: title)
        projects.forEach { submenu.addItem(item(for: $0, placement)) }
        if let choose = Command.withID(command)?.menuItem() {
            if !projects.isEmpty {
                submenu.addItem(.separator())
            }
            choose.title = String(localized: "Other…")
            submenu.addItem(choose)
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }

    private func item(for entry: RunnerProject, _ placement: ProjectPlacement) -> NSMenuItem {
        let item = NSMenuItem(title: entry.title, action: #selector(show(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = Choice(entry: entry, placement: placement)
        item.toolTip = entry.project.path
        return item
    }

    private struct Choice {
        let entry: RunnerProject
        let placement: ProjectPlacement
    }

    @objc private func show(_ sender: NSMenuItem) {
        if let choice = sender.representedObject as? Choice {
            ProjectWindows.shared.show(choice.entry.project, on: choice.entry.runner, as: choice.placement)
        }
    }
}
#endif
