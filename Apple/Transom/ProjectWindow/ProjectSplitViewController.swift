#if os(macOS)
import AppKit

/// A window's file tree beside what its tab shows.
final class ProjectSplitViewController: NSSplitViewController {
    weak var tab: TabWindowController?
    let content: TabContentViewController
    private(set) var pane: FileTreePane?
    private(set) var isOnScreen = false
    private let place = NSViewController()
    private var isTakingTree = false

    init(project: OpenProject) {
        content = TabContentViewController(project: project)
        super.init(nibName: nil, bundle: nil)
        place.view = NSView()
        let sidebar = NSSplitViewItem(sidebarWithViewController: place)
        sidebar.minimumThickness = 150
        sidebar.maximumThickness = 600
        sidebar.canCollapse = true
        sidebar.holdingPriority = .defaultLow + 10
        addSplitViewItem(sidebar)
        let main = NSSplitViewItem(viewController: content)
        main.minimumThickness = 300
        addSplitViewItem(main)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private var sidebar: NSSplitViewItem {
        splitViewItems[0]
    }

    // It comes before the window is drawn, so the tree is there when the tab is.
    override func viewWillAppear() {
        super.viewWillAppear()
        isOnScreen = true
        tab?.openWaitingFile()
        takeTree()
        // A new tab's window can become the key one before it has the tree.
        if let tab {
            ProjectWindows.shared.follow(tab)
        }
        // macOS can show a tab for a moment while it puts a window's tabs together, so which one is in
        // front is only certain afterwards.
        Task { ProjectWindows.shared.giveTreesToFrontTabs() }
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        content.tab = tab
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        isOnScreen = false
    }

    /// Shows the tree the window's tabs share, moving it here from the tab that had it.
    func takeTree() {
        guard let tab, isOnScreen else {
            return
        }
        let shared = ProjectWindows.shared.pane(for: tab)
        tab.restoredTree = nil
        guard shared.holder !== tab || pane !== shared else {
            return
        }
        isTakingTree = true
        if pane !== shared {
            pane?.view.removeFromSuperview()
            pane?.removeFromParent()
        }
        shared.view.removeFromSuperview()
        shared.removeFromParent()
        shared.holder?.split.pane = nil
        shared.holder = tab
        pane = shared
        place.addChild(shared)
        shared.view.frame = place.view.bounds
        shared.view.autoresizingMask = [.width, .height]
        shared.view.translatesAutoresizingMaskIntoConstraints = true
        place.view.addSubview(shared.view)
        sidebar.isCollapsed = shared.state.isCollapsed
        if !shared.state.isCollapsed {
            view.layoutSubtreeIfNeeded()
            splitView.setPosition(shared.state.width, ofDividerAt: 0)
        }
        isTakingTree = false
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        guard item.action == #selector(toggleSidebar(_:)), let item = item as? NSMenuItem else {
            return super.validateUserInterfaceItem(item)
        }
        item.title = sidebar.isCollapsed ? String(localized: "Show File Tree") : String(localized: "Hide File Tree")
        return true
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        guard let pane, isOnScreen, !isTakingTree else {
            return
        }
        pane.state.isCollapsed = sidebar.isCollapsed
        if !sidebar.isCollapsed, place.view.frame.width >= sidebar.minimumThickness {
            pane.state.width = place.view.frame.width
        }
        tab?.invalidateRestorableState()
    }

    func focusTree() {
        if sidebar.isCollapsed {
            sidebar.animator().isCollapsed = false
        }
        guard let outline = pane?.outline else {
            return
        }
        view.window?.makeFirstResponder(outline)
        if outline.selectedRow < 0, outline.numberOfRows > 0 {
            outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }
}
#endif
