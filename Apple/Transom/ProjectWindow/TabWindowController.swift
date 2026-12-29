#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// One tab, which on the Mac is a window of its own that macOS shows with the others. macOS handles the
/// tab bar, reordering, and dragging a tab out.
final class TabWindowController: NSWindowController {
    let project: OpenProject
    private(set) var file: OpenFile?
    /// How a relaunch left the tree of this tab's window, until the tree has been made.
    var restoredTree: TreeState?
    /// Whether this was its window's front tab before a relaunch, until it is again.
    var wasInFront = false
    var isPinned = false {
        didSet {
            showTabMarks()
            invalidateRestorableState()
        }
    }

    let split: ProjectSplitViewController
    // A tab that's restored behind another opens its file only once it's looked at.
    private var waitingPath: String?
    private var waitingPosition: EditorPosition?
    private var showsDuplicateName = false

    init(project: OpenProject) {
        self.project = project
        split = ProjectSplitViewController(project: project)
        let window = NSWindow(contentViewController: split)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "project \(project.runner.id) \(project.project.id)"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 480, height: 240)
        super.init(window: window)
        window.delegate = self
        window.toolbar = makeToolbar()
        window.isRestorable = true
        window.restorationClass = ProjectWindowRestoration.self
        window.identifier = NSUserInterfaceItemIdentifier("project")
        split.tab = self
        showTitle()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    var path: String? {
        file?.path ?? waitingPath
    }

    var isInFront: Bool {
        guard let window, window.isVisible else {
            return false
        }
        return window.tabGroup.map { $0.selectedWindow === window } ?? true
    }

    var position: EditorPosition? {
        file?.position ?? waitingPosition
    }

    /// Takes the first size and place of a window that isn't joining another's tabs.
    func placeNewWindow() {
        guard let window else {
            return
        }
        let front = ProjectWindows.shared.allTabs.last { $0 !== self && $0.isInFront }?.window
        let screen = (front?.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1200, height: 800)
        window.setContentSize(NSSize(width: min(screen.width * 0.8, 1300), height: min(screen.height * 0.85, 900)))
        window.center()
        if let front {
            let corner = front.cascadeTopLeft(from: NSPoint(x: front.frame.minX, y: front.frame.maxY))
            window.setFrameTopLeftPoint(corner)
        }
    }

    // MARK: The file

    /// Shows a file, which is opened the first time the tab is on screen.
    func show(_ path: String, at position: EditorPosition?) {
        waitingPath = path
        waitingPosition = position
        if split.isOnScreen {
            openWaitingFile()
        }
        showTitle()
        invalidateRestorableState()
    }

    func openWaitingFile() {
        guard let path = waitingPath else {
            return
        }
        let file = OpenFile(path: path, on: project.runner, at: waitingPosition)
        waitingPath = nil
        waitingPosition = nil
        self.file = file
        file.onStatusChange = { [weak self] in
            self?.statusChanged()
        }
        split.content.show(file)
        focusEditor()
    }

    func moved(_ path: String, to destination: String) {
        // An open file says so itself, once the runner has.
        if let moved = waitingPath?.moved(from: path, to: destination) {
            waitingPath = moved
            showTitle()
            invalidateRestorableState()
        }
    }

    private func statusChanged() {
        guard let file else {
            return
        }
        if let same = file.status.sameAs {
            // It was open already, under another path.
            let other = ProjectWindows.shared.tab(following: same)
            close()
            other?.window?.makeKeyAndOrderFront(nil)
            return
        }
        showTitle()
        showUnsaved()
        split.content.statusChanged()
        invalidateRestorableState()
        if let refusal = file.status.saveRefusal, refusal != shownRefusal {
            let name = file.path.lastPathComponent
            FailureAlert.show(String(localized: "“\(name)” couldn’t be saved"), refusal, over: window)
        }
        shownRefusal = file.status.saveRefusal
    }

    private var shownRefusal: RunnerError?

    func focusEditor() {
        split.content.focusEditor()
    }

    // MARK: What the window says

    func showTitle() {
        guard let window else {
            return
        }
        let project = project.project.name
        let place = self.project.runner.isThisMac ? project : "\(project) — \(self.project.runner.name)"
        if let path {
            window.title = path.lastPathComponent
            window.subtitle = place
            window.tab.toolTip = path.relative(to: self.project.project.path)
        } else {
            window.title = place
            window.subtitle = ""
            window.tab.toolTip = nil
        }
        window.representedURL = self.project.runner.isThisMac ? path.map { URL(filePath: $0) } : nil
        ProjectWindows.shared.nameTabs(of: self.project)
    }

    /// Adds the folder to the tab's name while another tab has a file of the same name.
    func showTabName(withFolder: Bool) {
        guard let window, let path else {
            return
        }
        let name = path.lastPathComponent
        window.tab.title = withFolder ? "\(name) — \(path.parentPath.lastPathComponent)" : name
    }

    func showUnsaved() {
        let isUnsaved = file?.isUnsaved
            ?? path.map { path in project.unsaved.contains { $0.path == path } } ?? false
        if window?.isDocumentEdited != isUnsaved {
            window?.isDocumentEdited = isUnsaved
            showTabMarks()
        }
        split.content.statusBar.update()
    }

    /// Shows on the tab whether it's pinned, and whether its file is unsaved, which macOS says only on the
    /// window's close button.
    private func showTabMarks() {
        guard let window else {
            return
        }
        var marks: [NSView] = []
        if isPinned {
            marks.append(Self.mark("pin.fill", String(localized: "Pinned"), size: 9))
        }
        if window.isDocumentEdited {
            marks.append(Self.mark("circle.fill", String(localized: "Unsaved"), size: 7))
        }
        window.tab.accessoryView = marks.isEmpty ? nil : NSStackView(views: marks)
    }

    private static func mark(_ symbol: String, _ description: String, size: CGFloat) -> NSView {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description) ?? NSImage()
        let view = NSImageView(image: image)
        view.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        view.contentTintColor = .secondaryLabelColor
        return view
    }

    override func invalidateRestorableState() {
        super.invalidateRestorableState()
        window?.invalidateRestorableState()
    }

    private func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "project")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        return toolbar
    }

    /// Leaves the window with no file, once its last one is closed.
    func closeFile() {
        ProjectWindows.shared.remember(self)
        file?.close()
        file = nil
        waitingPath = nil
        waitingPosition = nil
        isPinned = false
        split.content.showNothing()
        showTitle()
        showUnsaved()
        invalidateRestorableState()
        split.focusTree()
    }
}

extension TabWindowController: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    /// Every item is the system's own. Without this method, though, AppKit shows none of them.
    func toolbar(
        _: NSToolbar, itemForItemIdentifier _: NSToolbarItem.Identifier, willBeInsertedIntoToolbar _: Bool
    ) -> NSToolbarItem? {
        nil
    }
}

extension TabWindowController: NSWindowDelegate {
    func windowWillClose(_: Notification) {
        ProjectWindows.shared.closed(self)
        file?.close()
        // The delegate and the split view's own reference go with the window.
        split.content.showNothing()
    }

    func windowDidBecomeKey(_: Notification) {
        split.takeTree()
        split.content.statusBar.update()
        ProjectWindows.shared.follow(self)
        // The tab that was in front before has to record that it isn't any more.
        for other in window?.tabbedWindows ?? [] {
            other.invalidateRestorableState()
        }
    }

    func windowWillReturnUndoManager(_: NSWindow) -> UndoManager? {
        project.undoManager
    }
}

extension ProjectWindows {
    func nameTabs(of project: OpenProject) {
        let tabs = tabs(of: project)
        let names = tabs.compactMap { $0.path?.lastPathComponent }
        for tab in tabs {
            let isRepeated = names.filter { $0 == tab.path?.lastPathComponent }.count > 1
            tab.showTabName(withFolder: isRepeated)
        }
    }

    /// Selects the tab's file in the tree, when that's turned on.
    func follow(_ tab: TabWindowController) {
        if followsOpenFile, let path = tab.path {
            tab.split.pane?.reveal(path)
        }
    }
}
#endif
