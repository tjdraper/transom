#if os(macOS)
import AppKit
import TransomKit

/// Every open project, with the tabs that show its files. A project has one window, until one of its
/// tabs is dragged out into another.
final class ProjectWindows: NSObject {
    static let shared = ProjectWindows()

    private static let followsOpenFileKey = "FollowsOpenFile"

    struct ClosedTab {
        let path: String
        let position: EditorPosition?
        let isPinned: Bool
    }

    private struct Entry {
        let project: OpenProject
        var tabs: [TabWindowController] = []
        var panes: [FileTreePane] = []
        var closed: [ClosedTab] = []
    }

    private static let closedTabsKept = 50

    private var entries: [Entry] = []

    var isEmpty: Bool {
        entries.isEmpty
    }

    /// Whether the tree always selects the file in front.
    var followsOpenFile: Bool {
        get { UserDefaults.standard.object(forKey: Self.followsOpenFileKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.followsOpenFileKey) }
    }

    // MARK: Projects

    /// Shows a project, in the window it already has or in a new one.
    func show(_ project: Project, on runner: Runner) {
        if let index = index(of: project, on: runner) {
            let tabs = entries[index].tabs
            let front = tabs.first { $0.window?.tabGroup?.selectedWindow === $0.window } ?? tabs.first
            front?.window?.makeKeyAndOrderFront(nil)
            return
        }
        let tab = addTab(to: openProject(project, on: runner))
        tab.placeNewWindow()
        tab.window?.makeKeyAndOrderFront(nil)
    }

    /// The open project, or one opened now for a window that's about to show it.
    func openProject(_ project: Project, on runner: Runner) -> OpenProject {
        if let index = index(of: project, on: runner) {
            return entries[index].project
        }
        let open = OpenProject(project, on: runner)
        open.onUnsavedChange = { [weak self, weak open] in
            for tab in self?.tabs(of: open) ?? [] {
                tab.showUnsaved()
            }
        }
        entries.append(Entry(project: open))
        return open
    }

    private func index(of project: Project, on runner: Runner) -> Int? {
        entries.firstIndex { $0.project.runner === runner && $0.project.project.id == project.id }
    }

    private func index(of project: OpenProject?) -> Int? {
        entries.firstIndex { $0.project === project }
    }

    var allTabs: [TabWindowController] {
        entries.flatMap(\.tabs)
    }

    func tabs(of project: OpenProject?) -> [TabWindowController] {
        index(of: project).map { entries[$0].tabs } ?? []
    }

    func closeAll(on runner: Runner) {
        for tab in allTabs where tab.project.runner === runner {
            tab.window?.close()
        }
    }

    // MARK: Tabs

    /// Makes a tab with no window on screen yet.
    func addTab(to project: OpenProject) -> TabWindowController {
        let tab = TabWindowController(project: project)
        if let index = index(of: project) {
            entries[index].tabs.append(tab)
        }
        return tab
    }

    /// Shows a file: in the tab it's open in, in `source` when that has no file, or in a new tab after it.
    @discardableResult
    func open(
        _ path: String, in project: OpenProject, from source: TabWindowController?, at position: EditorPosition? = nil
    ) -> TabWindowController {
        if let tab = tab(showing: path, on: project.runner) {
            tab.window?.makeKeyAndOrderFront(nil)
            tab.focusEditor()
            return tab
        }
        let source = source ?? tabs(of: project).first { $0.window?.isMainWindow == true } ?? tabs(of: project).first
        if let source, source.path == nil {
            source.show(path, at: position)
            source.window?.makeKeyAndOrderFront(nil)
            source.focusEditor()
            return source
        }
        let tab = addTab(to: project)
        tab.show(path, at: position)
        if let source = source?.window, let window = tab.window {
            source.addTabbedWindow(window, ordered: .above)
        } else {
            tab.placeNewWindow()
        }
        tab.window?.makeKeyAndOrderFront(nil)
        tab.focusEditor()
        return tab
    }

    /// The tab a file is open in, in whichever project. A file is in one tab at a time, as a document is
    /// in one window at a time in other apps.
    func tab(showing path: String, on runner: Runner) -> TabWindowController? {
        entries.filter { $0.project.runner === runner }.flatMap(\.tabs)
            .first { $0.path?.utf8.elementsEqual(path.utf8) == true }
    }

    /// The tab whose file is `link`'s.
    func tab(following link: DocumentLink) -> TabWindowController? {
        allTabs.first { $0.file?.link === link }
    }

    func closed(_ tab: TabWindowController) {
        guard let index = index(of: tab.project) else {
            return
        }
        remember(tab)
        entries[index].tabs.removeAll { $0 === tab }
        entries[index].panes.removeAll { $0.holder == nil || $0.holder === tab }
        if entries[index].tabs.isEmpty {
            entries[index].project.close()
            entries.remove(at: index)
        }
    }

    /// Keeps where a tab was, so it can be opened again.
    func remember(_ tab: TabWindowController) {
        guard let index = index(of: tab.project), let path = tab.path else {
            return
        }
        entries[index].closed.append(ClosedTab(path: path, position: tab.position, isPinned: tab.isPinned))
        entries[index].closed = entries[index].closed.suffix(Self.closedTabsKept)
    }

    func canReopenTab(in project: OpenProject) -> Bool {
        index(of: project).map { !entries[$0].closed.isEmpty } ?? false
    }

    func reopenTab(in project: OpenProject, from source: TabWindowController) {
        guard let index = index(of: project), let closed = entries[index].closed.popLast() else {
            return
        }
        let tab = open(closed.path, in: project, from: source, at: closed.position)
        tab.isPinned = closed.isPinned
    }

    /// Takes note of a file or folder that was moved here, for tabs that haven't opened theirs yet.
    func moved(_ path: String, to destination: String, on runner: Runner) {
        for tab in entries.filter({ $0.project.runner === runner }).flatMap(\.tabs) {
            tab.moved(path, to: destination)
        }
    }

    // MARK: Relaunching

    /// Brings forward the tabs that were in front, once macOS has put the windows' tabs together.
    func finishRestoring() {
        for tab in allTabs where tab.wasInFront {
            tab.wasInFront = false
            if let window = tab.window, let group = window.tabGroup, group.selectedWindow !== window {
                group.selectedWindow = window
            }
        }
        giveTreesToFrontTabs()
    }

    // MARK: The file tree

    func giveTreesToFrontTabs() {
        for tab in allTabs where tab.isInFront {
            tab.split.takeTree()
        }
    }

    /// The tree for the window `tab` is in: the one its other tabs share, or a new one, left as the
    /// project's last one was.
    func pane(for tab: TabWindowController) -> FileTreePane {
        guard let index = index(of: tab.project), let window = tab.window else {
            return FileTreePane(project: tab.project, state: tab.restoredTree ?? TreeState())
        }
        let group = window.tabGroup
        let shared = entries[index].panes.first { pane in
            guard let holder = pane.holder?.window else {
                return false
            }
            return holder === window || (group != nil && holder.tabGroup === group)
        }
        if let shared {
            // After a relaunch, a tab from the back can come first, and it doesn't know how the tree was.
            if let state = tab.restoredTree {
                shared.restore(state)
            }
            return shared
        }
        let state = tab.restoredTree ?? entries[index].panes.last?.state ?? TreeState()
        let pane = FileTreePane(project: tab.project, state: state)
        entries[index].panes.append(pane)
        return pane
    }
}
#endif
