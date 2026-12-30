#if os(macOS)
import AppKit
import TransomKit

/// A window with a project's files in it: the project's own, or one a tab was moved out to.
class EditorWindowController: NSWindowController, EditorAreaOwner, NSWindowDelegate {
    let project: OpenProject
    let area: EditorArea
    let statusBar: StatusBar

    init(project: OpenProject, window: NSWindow) {
        self.project = project
        area = EditorArea(project: project)
        statusBar = StatusBar(project: project)
        super.init(window: window)
        window.isReleasedWhenClosed = false
        window.isRestorable = true
        window.restorationClass = WindowRestoration.self
        window.delegate = self
        area.owner = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// The editors, with the status bar below them.
    func makeContent() -> NSViewController {
        let content = NSViewController()
        let view = NSView()
        content.view = view
        content.addChild(area)
        for part in [area.view, statusBar] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            area.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            area.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            area.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            area.view.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        return content
    }

    /// The project's name, with its runner's when that isn't this Mac.
    var projectTitle: String {
        let name = project.project.name
        return project.runner.isThisMac ? name : "\(name) — \(project.runner.name)"
    }

    func showTitle() {
        // Each kind of window has its own.
    }

    func showUnsaved() {
        for part in area.parts {
            part.tabBar.update()
        }
        statusBar.update()
    }

    func record(into _: NSCoder) {
        // Each kind of window has its own.
    }

    func recordSoon() {
        window?.invalidateRestorableState()
    }

    // MARK: What the editors say

    func frontChanged() {
        statusBar.tab = area.front
        showTitle()
    }

    func changed(_ tab: FileTab) {
        if tab === area.front {
            showTitle()
        }
        showUnsaved()
        recordSoon()
    }

    func cursorMoved() {
        statusBar.update()
        recordSoon()
    }

    func arrangementChanged() {
        recordSoon()
    }

    func areaEmptied() {
        frontChanged()
    }

    // MARK: What the window says

    func windowDidBecomeKey(_: Notification) {
        MainMenu.showShortcuts(in: .active)
        area.refreshEditors()
        statusBar.update()
    }

    func windowDidChangeOcclusionState(_: Notification) {
        if window?.isVisible == true {
            area.refreshEditors()
        }
    }

    func windowWillClose(_: Notification) {
        area.closeAll()
    }

    func windowWillReturnUndoManager(_: NSWindow) -> UndoManager? {
        project.undoManager
    }

    func window(_: NSWindow, willEncodeRestorableState state: NSCoder) {
        record(into: state)
    }
}
#endif
