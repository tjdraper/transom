#if os(macOS)
import AppKit
import TransomKit

/// A project's one window: its tree, its editors, and the status bar. macOS shows it as a tab beside
/// other projects' when they're together, and handles that bar, reordering, and dragging out.
final class ProjectWindowController: EditorWindowController {
    let project: OpenProject
    let split: ProjectSplitViewController
    /// Whether this was its window's front tab before a relaunch, until it is again.
    var wasInFront = false
    private let projectMenu = ProjectMenu()
    private let editorsAndSearch = EditorSplit(isSideBySide: false)
    // It keeps what it found while it's closed.
    private lazy var search = SearchPanel(in: project)
    private var isSearchOpen = false
    private var searchShare: CGFloat = 0.45

    init(project: OpenProject, tree: TreeState = TreeState()) {
        self.project = project
        split = ProjectSplitViewController(tree: FileTreePane(project: project, state: tree))
        let window = ProjectWindow(contentViewController: split)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .unified
        // The toolbar has the project's name, as something to click.
        window.titleVisibility = .hidden
        window.tabbingIdentifier = "project"
        window.contentMinSize = NSSize(width: 480, height: 240)
        window.identifier = WindowRestoration.project
        super.init(workspace: project, window: window)
        editorsAndSearch.setViews([area.view], shares: [1])
        split.add(makeContent())
        split.pane.window = self
        split.onTreeChange = { [weak self] in
            self?.recordSoon()
        }
        window.toolbar = makeToolbar()
        showTitle()
    }

    // MARK: The file tree

    // Not the system's `toggleSidebar`, which works only with the system's own sidebars.
    @objc func toggleFileTree(_: Any?) {
        let hadKeyboard = split.treeHasKeyboard
        split.toggleTree()
        if hadKeyboard, split.isTreeHidden {
            area.front?.focus()
        }
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard item.action == #selector(toggleFileTree(_:)) else {
            return super.validateMenuItem(item)
        }
        item.title = split.isTreeHidden
            ? String(localized: "Show File Tree") : String(localized: "Hide File Tree")
        return true
    }

    // MARK: Finding in files

    override var editors: NSView {
        editorsAndSearch
    }

    override var searchPanel: SearchPanel? {
        isSearchOpen ? search : nil
    }

    override var front: FileTab? {
        guard let searchPanel, searchPanel.isPreviewUsed else {
            return area.front
        }
        return searchPanel.previewed
    }

    override var parts: [EditorPart] {
        area.parts + (searchPanel.map { [$0.part] } ?? [])
    }

    override func areaUsed() {
        searchPanel?.editorsUsed()
        super.areaUsed()
    }

    func openSearch(replacing: Bool, lookingFor text: String?) {
        if let folders = split.pane.searchedFolders {
            search.look(in: folders.paths, includingIgnored: folders.areIgnored)
        }
        window?.makeKeyAndOrderFront(nil)
        if !isSearchOpen {
            isSearchOpen = true
            search.controller = self
            editorsAndSearch.setViews([area.view, search], shares: [1 - searchShare, searchShare])
        }
        search.open(replacing: replacing, lookingFor: text)
    }

    func closeSearch() {
        guard isSearchOpen else {
            return
        }
        let hadKeyboard = search.hasKeyboard
        searchShare = editorsAndSearch.shares.last ?? searchShare
        search.close()
        isSearchOpen = false
        editorsAndSearch.setViews([area.view], shares: [1])
        showStatus()
        if hadKeyboard {
            if let front = area.front {
                front.focus()
            } else {
                split.focusTree()
            }
        }
    }

    // MARK: The window

    var isInFront: Bool {
        guard let window, window.isVisible else {
            return false
        }
        return window.tabGroup.map { $0.selectedWindow === window } ?? true
    }

    /// Takes the first size and place of a window that isn't joining another's tabs.
    func placeNewWindow(near front: NSWindow?) {
        guard let window else {
            return
        }
        let screen = (front?.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1200, height: 800)
        window.setContentSize(NSSize(width: min(screen.width * 0.8, 1300), height: min(screen.height * 0.85, 900)))
        window.center()
        if let front {
            let corner = front.cascadeTopLeft(from: NSPoint(x: front.frame.minX, y: front.frame.maxY))
            window.setFrameTopLeftPoint(corner)
        }
    }

    private var title: String {
        project.title ?? ""
    }

    override func showTitle() {
        window?.title = title
        window?.tab.toolTip = project.project.path
        projectItem?.title = title
    }

    override func showUnsaved() {
        super.showUnsaved()
        window?.isDocumentEdited = project.hasUnsaved
    }

    override func frontChanged() {
        super.frontChanged()
        followOpenFile()
    }

    /// Selects the file in front in the tree, when that's turned on.
    func followOpenFile() {
        if Settings.shared.display[.followOpenFile], let tab = area.front {
            split.pane.reveal(tab.path)
        }
    }

    override func areaEmptied() {
        super.areaEmptied()
        if window?.isKeyWindow == true {
            split.focusTree()
        }
    }

    override func record(into state: NSCoder) {
        ProjectWindowRecord(
            project: ProjectRecord(project), tree: split.pane.state, area: area.record, isInFront: isInFront
        )
        .encode(into: state)
    }

    override func windowDidBecomeKey(_ notification: Notification) {
        super.windowDidBecomeKey(notification)
        // The project that was in front before has to record that it isn't any more.
        for other in window?.tabbedWindows ?? [] {
            other.invalidateRestorableState()
        }
    }

    /// Those in its file windows too, which go with it.
    override var closingTabs: [FileTab] {
        ProjectWindows.shared.windows(of: project).flatMap(\.area.tabs)
    }

    override func windowShouldClose(_ window: NSWindow) -> Bool {
        guard super.windowShouldClose(window) else {
            return false
        }
        guard project.copies.isCopying else {
            return true
        }
        let alert = StopCopyingAlert.make(String(localized: "Close the project, and stop copying files?"))
        alert.beginSheetModal(for: window) { [project] response in
            if response == .alertFirstButtonReturn {
                project.copies.stop()
                window.close()
            }
        }
        return false
    }

    override func windowWillClose(_ notification: Notification) {
        closeSearch()
        super.windowWillClose(notification)
        ProjectWindows.shared.closed(self)
    }

    // MARK: The toolbar

    private var projectItem: NSMenuToolbarItem? {
        window?.toolbar?.items.lazy.compactMap { $0 as? NSMenuToolbarItem }.first
    }

    private func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "project")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        return toolbar
    }
}

extension ProjectWindowController: NSToolbarDelegate {
    private static let fileTreeItemID = NSToolbarItem.Identifier("fileTree")
    private static let projectItemID = NSToolbarItem.Identifier("projectMenu")

    func toolbarDefaultItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.fileTreeItemID, Self.projectItemID, .flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar _: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.fileTreeItemID: makeFileTreeItem()
        case Self.projectItemID: makeProjectItem()
        default: nil
        }
    }

    private func makeFileTreeItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: Self.fileTreeItemID)
        item.label = String(localized: "File Tree")
        item.toolTip = String(localized: "Hide or show the file tree")
        item.image = NSImage(systemSymbolName: "sidebar.leading", accessibilityDescription: item.label)
        item.isBordered = true
        item.target = self
        item.action = #selector(toggleFileTree(_:))
        return item
    }

    private func makeProjectItem() -> NSToolbarItem {
        let item = NSMenuToolbarItem(itemIdentifier: Self.projectItemID)
        item.title = title
        item.label = String(localized: "Project")
        item.toolTip = String(localized: "Show another project")
        item.menu = projectMenu.menu
        item.showsIndicator = true
        return item
    }
}

/// The system names its commands for tabs as if there were one kind.
private final class ProjectWindow: NSWindow {
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let isValid = super.validateMenuItem(item)
        if item.action == #selector(toggleTabBar(_:)) {
            item.title = tabGroup?.isTabBarVisible == true
                ? String(localized: "Hide Project Tab Bar") : String(localized: "Show Project Tab Bar")
        } else if item.action == #selector(toggleTabOverview(_:)) {
            item.title = tabGroup?.isOverviewVisible == true
                ? String(localized: "Hide All Project Tabs") : String(localized: "Show All Project Tabs")
        }
        return isValid
    }

    /// The tab bar's plus button.
    override func newWindowForTab(_ sender: Any?) {
        NSApp.sendAction(#selector(AppDelegate.openProjectInTab(_:)), to: nil, from: sender)
    }
}
#endif
