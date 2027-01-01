#if os(macOS)
import AppKit
import TransomKit

/// Whether a project that's opened gets a tab beside the project in front, or a window.
enum ProjectPlacement {
    /// As "Prefer tabs when opening documents" in System Settings has it.
    case asPreferred
    case tab, window

    func isTab(beside front: NSWindow?) -> Bool {
        guard let front else {
            return false
        }
        switch self {
        case .tab: return true
        case .window: return false
        case .asPreferred:
            return switch NSWindow.userTabbingPreference {
            case .always: true
            case .inFullScreen: front.styleMask.contains(.fullScreen)
            case .manual: false
            @unknown default: false
            }
        }
    }
}

/// Every open project, and the files open in none. A project has one window, and any number of windows its files'
/// tabs were moved out to.
final class ProjectWindows: NSObject {
    static let shared = ProjectWindows()

    private static let closedTabsKept = 50

    private struct ClosedTab {
        let path: String
        let position: EditorPosition?
        let isPinned: Bool
    }

    private struct Entry {
        let workspace: Workspace
        var window: ProjectWindowController?
        var fileWindows: [FileWindowController] = []
        var closedTabs: [ClosedTab] = []
    }

    private var entries: [Entry] = []

    var isEmpty: Bool {
        entries.allSatisfy { $0.window == nil && $0.fileWindows.isEmpty }
    }

    var projects: [OpenProject] {
        entries.compactMap(\.workspace.openProject)
    }

    var workspaces: [Workspace] {
        entries.map(\.workspace)
    }

    private func index(of workspace: Workspace) -> Int? {
        entries.firstIndex { $0.workspace === workspace }
    }

    /// Nil for files in no project, which have only file windows.
    func window(of workspace: Workspace) -> ProjectWindowController? {
        index(of: workspace).flatMap { entries[$0].window }
    }

    /// Every window with the workspace's files in it.
    func windows(of workspace: Workspace) -> [EditorWindowController] {
        guard let index = index(of: workspace) else {
            return []
        }
        return (entries[index].window.map { [$0] } ?? []) + entries[index].fileWindows
    }

    /// The project's window that was used last.
    var front: ProjectWindowController? {
        NSApp.orderedWindows.lazy.compactMap { $0.windowController as? ProjectWindowController }.first
    }

    /// Shows every file as the settings have it now.
    func displayChanged() {
        for part in workspaces.flatMap(windows(of:)).flatMap(\.parts) {
            part.displayChanged()
        }
    }

    /// Shows the shortcuts on every tab as they are now.
    func shortcutsChanged() {
        for part in workspaces.flatMap(windows(of:)).flatMap(\.parts) {
            part.tabBar.update()
        }
    }

    /// Has every tree select the file in front, when that's turned on.
    func followOpenFiles() {
        for project in projects {
            window(of: project)?.followOpenFile()
        }
    }

    // MARK: Opening projects

    /// The open project, or one opened now for a window that's about to show it.
    func openProject(_ project: Project, on runner: Runner) -> OpenProject {
        if let open = projects.first(where: { $0.runner === runner && $0.project.id == project.id }) {
            return open
        }
        let open = OpenProject(project, on: runner)
        add(open)
        return open
    }

    private func add(_ workspace: Workspace) {
        workspace.onUnsavedChange = { [weak self, weak workspace] in
            guard let workspace else {
                return
            }
            self?.windows(of: workspace).forEach { $0.showUnsaved() }
        }
        entries.append(Entry(workspace: workspace))
    }

    /// What the runner's files that are open without a project belong to, all of them together.
    func looseFiles(on runner: Runner) -> LooseFiles {
        if let loose = workspaces.lazy.compactMap({ $0 as? LooseFiles }).first(where: { $0.runner === runner }) {
            return loose
        }
        let loose = LooseFiles(on: runner)
        add(loose)
        return loose
    }

    /// Shows a project, in the window it already has or in a new one.
    func show(_ project: Project, on runner: Runner, as placement: ProjectPlacement = .asPreferred) {
        let project = openProject(project, on: runner)
        if let window = window(of: project)?.window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let front = front?.window
        let controller = addWindow(to: project)
        guard let window = controller.window else {
            return
        }
        if let front, placement.isTab(beside: front) {
            if front.isMiniaturized {
                front.deminiaturize(nil)
            }
            front.addTabbedWindow(window, ordered: .above)
            window.makeKeyAndOrderFront(nil)
        } else {
            controller.placeNewWindow(near: front)
            // Otherwise macOS follows its own setting, even when a window was asked for.
            window.tabbingMode = .disallowed
            window.makeKeyAndOrderFront(nil)
            window.tabbingMode = .automatic
        }
    }

    /// Makes a project's window, which isn't on screen yet.
    func addWindow(to project: OpenProject, tree: TreeState = TreeState()) -> ProjectWindowController {
        let controller = ProjectWindowController(project: project, tree: tree)
        if let index = index(of: project) {
            entries[index].window = controller
        }
        return controller
    }

    func addFileWindow(to workspace: Workspace) -> FileWindowController {
        let controller = FileWindowController(workspace: workspace)
        if let index = index(of: workspace) {
            entries[index].fileWindows.append(controller)
        }
        return controller
    }

    // MARK: Closing

    func closed(_ controller: FileWindowController) {
        if let index = index(of: controller.workspace) {
            entries[index].fileWindows.removeAll { $0 === controller }
        }
    }

    /// A project's file windows go with its own.
    func closed(_ controller: ProjectWindowController) {
        if let index = index(of: controller.project) {
            // It's closing already.
            entries[index].window = nil
            close(controller.project)
        }
    }

    func closeAll(on runner: Runner) {
        for workspace in workspaces where workspace.runner === runner {
            close(workspace)
        }
    }

    private func close(_ workspace: Workspace) {
        guard let index = index(of: workspace) else {
            return
        }
        let entry = entries.remove(at: index)
        entry.fileWindows.forEach { $0.close() }
        entry.window?.close()
        workspace.copies.stop()
        workspace.openProject?.close()
    }

    // MARK: Files

    /// Shows a file in the project's own window.
    @discardableResult
    func open(_ path: String, in project: OpenProject, goingTo place: EditorPosition.Place? = nil) -> FileTab? {
        guard let controller = window(of: project) else {
            return nil
        }
        controller.window?.makeKeyAndOrderFront(nil)
        return controller.area.open(path, goingTo: place)
    }

    /// Gives a tab a window of its own, where it was let go or near the window it was in.
    func moveToNewWindow(_ tab: FileTab, at point: NSPoint? = nil) {
        let source = tab.window
        if let controller = source?.windowController as? FileWindowController, controller.area.tabs.count == 1 {
            // It has one already, which only has to move.
            if let point {
                source?.setFrameTopLeftPoint(Self.corner(for: point))
            }
            return
        }
        let controller = addFileWindow(to: tab.workspace)
        if let source, let part = tab.part {
            let corner = point.map(Self.corner(for:))
                ?? source.cascadeTopLeft(from: NSPoint(x: source.frame.minX, y: source.frame.maxY))
            controller.placeNewWindow(editorSize: part.bounds.size, at: corner, from: source)
        }
        tab.part?.take(tab)
        controller.area.active.insert(tab)
        controller.area.active.show(tab)
        controller.window?.makeKeyAndOrderFront(nil)
        tab.focus()
    }

    /// Puts the pointer on the tab of a window that's dropped there.
    private static func corner(for point: NSPoint) -> NSPoint {
        NSPoint(x: point.x - 100, y: point.y + 45)
    }

    /// Keeps where a tab was, so it can be opened again.
    func remember(_ tab: FileTab) {
        // An empty scratch file is gone once it's closed.
        guard let index = index(of: tab.workspace), !(tab.isScratch && tab.file?.size == 0) else {
            return
        }
        entries[index].closedTabs.append(ClosedTab(path: tab.path, position: tab.position, isPinned: tab.isPinned))
        entries[index].closedTabs = entries[index].closedTabs.suffix(Self.closedTabsKept)
    }

    /// Has a file that's gone for good not be opened again.
    func forgetClosed(_ path: String, on runner: Runner) {
        for index in entries.indices where entries[index].workspace.runner === runner {
            entries[index].closedTabs.removeAll { $0.path == path }
        }
    }

    func canReopenTab(in workspace: Workspace) -> Bool {
        index(of: workspace).map { !entries[$0].closedTabs.isEmpty } ?? false
    }

    func reopenTab(in area: EditorArea) {
        guard let index = index(of: area.workspace), let closed = entries[index].closedTabs.popLast() else {
            return
        }
        area.open(closed.path, at: closed.position, isPinned: closed.isPinned)
    }

    /// Takes note of a file or folder that was moved here, for tabs that haven't opened theirs yet.
    func moved(_ path: String, to destination: String, on runner: Runner) {
        for workspace in workspaces where workspace.runner === runner {
            workspace.recentFiles.moved(path, to: destination)
            for tab in windows(of: workspace).flatMap(\.area.tabs) {
                tab.moved(path, to: destination)
            }
        }
    }

    /// Takes note of a change to an open file's text, for the search results that are about it.
    func changed(_ file: OpenFile, _ changes: [Change]) {
        for entry in entries where entry.workspace.runner === file.runner {
            entry.window?.searchPanel?.search.changed(file, changes)
        }
    }

    /// The last replacement in many files, when it made `changes`, or, without any given, when it's in the file.
    func replacement(in file: OpenFile, that changes: [Change]? = nil) -> GroupReplacement? {
        projects.lazy.filter { $0.runner === file.runner }.compactMap(\.replacements.last).first { replacement in
            changes.map { replacement.made($0, to: file.path) } ?? replacement.includes(file.path)
        }
    }

    // MARK: Relaunching

    /// Brings forward the projects that were in front, once macOS has put the windows' tabs together.
    func finishRestoring() {
        for controller in entries.compactMap(\.window) where controller.wasInFront {
            controller.wasInFront = false
            if let window = controller.window, let group = window.tabGroup, group.selectedWindow !== window {
                group.selectedWindow = window
            }
        }
        // A file window's project always has a window too.
        for project in projects where window(of: project) == nil {
            show(project.project, on: project.runner, as: .window)
        }
        for workspace in workspaces {
            windows(of: workspace).forEach { $0.area.front?.focus() }
        }
    }

    /// Closes the windows of a project that isn't on its runner any more, when they've just come back and
    /// none of their files has unsaved edits.
    func dropIfUnneeded(_ project: OpenProject) async {
        let paths = Set(windows(of: project).flatMap(\.area.tabs).map(\.path))
        guard let unsaved = try? await project.runner.client.unsavedPaths(), paths.isDisjoint(with: unsaved) else {
            return
        }
        close(project)
        if isEmpty {
            NSApp.sendAction(#selector(AppDelegate.showProjects(_:)), to: nil, from: nil)
        }
    }
}
#endif
