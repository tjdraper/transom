#if os(macOS)
import AppKit
import TransomKit

/// What the commands about the project, and about where a file is in it, do.
extension EditorWindowController {
    private static let needingAProject: Set<Selector> = [
        #selector(goToFile(_:)), #selector(showRecentFiles(_:)), #selector(findInFiles(_:)),
        #selector(replaceInFiles(_:)), #selector(focusFileTree(_:)), #selector(copyRelativePath(_:)),
        #selector(closeProject(_:)),
    ]

    /// Whether a command about the project can run, or nil when it's about something else, or needs only a project.
    func canUseProject(_ action: Selector, _ tab: FileTab?) -> Bool? {
        let project = workspace.openProject
        switch action {
        case #selector(revealOpenFile(_:)):
            return project.map { tab?.path.isInside($0.project.path) == true } ?? false
        case #selector(showProjectWindow(_:)):
            return self is FileWindowController && project != nil
        case #selector(openProjectOfFile(_:)):
            return projectOnList(with: tab) != nil
        default:
            return project == nil && Self.needingAProject.contains(action) ? false : nil
        }
    }

    @objc func showProjectWindow(_: Any?) {
        ProjectWindows.shared.window(of: workspace)?.window?.makeKeyAndOrderFront(nil)
    }

    /// The project on the runner's list that a file in no project's window is in. The innermost one, when several are.
    private func projectOnList(with tab: FileTab?) -> Project? {
        guard let tab, workspace.openProject == nil else {
            return nil
        }
        return workspace.runner.projects.filter { tab.path.isInside($0.path) && $0.state != "missing" }
            .max { $0.path.utf8.count < $1.path.utf8.count }
    }

    /// Opens the project a file is in, and moves the file's tab there, with what's unsaved in it.
    @objc func openProjectOfFile(_ sender: Any?) {
        guard let tab = tab(for: sender), let project = projectOnList(with: tab) else {
            return
        }
        let runner = workspace.runner
        ProjectWindows.shared.show(project, on: runner)
        let moved = ProjectWindows.shared.open(tab.path, in: ProjectWindows.shared.openProject(project, on: runner))
        if let position = tab.position {
            moved?.go(to: position)
        }
        area.close(tab)
    }

    @objc func focusFileTree(_: Any?) {
        showProjectWindow(nil)
        ProjectWindows.shared.window(of: workspace)?.split.focusTree()
    }

    @objc func revealOpenFile(_ sender: Any?) {
        guard let tab = tab(for: sender) else {
            return
        }
        focusFileTree(nil)
        ProjectWindows.shared.window(of: workspace)?.split.pane.reveal(tab.path)
    }

    @objc func copyPath(_ sender: Any?) {
        copy(tab(for: sender)?.path)
    }

    @objc func copyRelativePath(_ sender: Any?) {
        copy(tab(for: sender).map { workspace.shownPath(of: $0.path) })
    }

    private func copy(_ path: String?) {
        guard let path else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }
}
#endif
