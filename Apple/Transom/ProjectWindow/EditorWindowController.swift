#if os(macOS)
import AppKit
import TransomKit

/// A window with files in it: a project's own, or one without a tree.
class EditorWindowController: NSWindowController, EditorAreaOwner, NSWindowDelegate {
    let workspace: Workspace
    let area: EditorArea
    let statusBar: StatusBar
    private weak var usedFile: OpenFile?

    init(workspace: Workspace, window: NSWindow) {
        self.workspace = workspace
        area = EditorArea(workspace: workspace)
        statusBar = StatusBar(workspace: workspace)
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

    /// The tab being used, which commands about a file's text work on.
    var front: FileTab? {
        area.front
    }

    /// While finding in all of the project's files.
    var searchPanel: SearchPanel? {
        nil
    }

    /// Everything that shows a file.
    var parts: [EditorPart] {
        area.parts
    }

    /// The editors, and whatever else is above the status bar.
    var editors: NSView {
        area.view
    }

    /// The editors, with the status bar below them.
    func makeContent() -> NSViewController {
        let content = NSViewController()
        let view = NSView()
        content.view = view
        content.addChild(area)
        let editors = editors
        for part in [editors, statusBar] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            editors.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            editors.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editors.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            editors.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        return content
    }

    func showTitle() {
        // Each kind of window has its own.
    }

    func showUnsaved() {
        for part in parts {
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

    func areaUsed() {
        showStatus()
    }

    func showStatus() {
        if statusBar.tab !== front {
            statusBar.tab = front
        }
        noteUsedFile()
    }

    private func noteUsedFile() {
        if usedFile !== front?.file {
            usedFile?.automaticSaving.left()
            usedFile = front?.file
        }
    }

    func frontChanged() {
        showStatus()
        statusBar.update()
        noteRecent()
        showTitle()
    }

    private func noteRecent() {
        if let front = area.front, !front.isScratch {
            workspace.recentFiles.add(front.path)
        }
    }

    func changed(_ tab: FileTab) {
        if tab === area.front {
            showTitle()
            noteUsedFile()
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
        noteRecent()
        refreshEditors()
        statusBar.update()
    }

    func windowDidResignMain(_: Notification) {
        usedFile?.automaticSaving.wentElsewhere()
    }

    func windowDidChangeOcclusionState(_: Notification) {
        if window?.isVisible == true {
            refreshEditors()
        }
    }

    private func refreshEditors() {
        for part in parts {
            part.front?.cameBack()
        }
    }

    /// Every tab that closes with the window.
    var closingTabs: [FileTab] {
        area.tabs
    }

    /// A command that waits for a file mustn't go on without what's unsaved in it, so that's asked about first.
    func windowShouldClose(_ window: NSWindow) -> Bool {
        let closing = closingTabs
        guard let file = closing.lazy.compactMap(\.file).first(where: { $0.needsDecision(closing: closing) }) else {
            return true
        }
        Task {
            if await file.decideUnsaved(over: window) {
                window.performClose(nil)
            }
        }
        return false
    }

    func windowWillClose(_: Notification) {
        area.closeAll()
    }

    func windowWillReturnUndoManager(_: NSWindow) -> UndoManager? {
        workspace.undoManager
    }

    func window(_: NSWindow, willEncodeRestorableState state: NSCoder) {
        record(into: state)
    }
}
#endif
