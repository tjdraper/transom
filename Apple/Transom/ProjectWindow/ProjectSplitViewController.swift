#if os(macOS)
import AppKit

/// A project's file tree beside its editors. The tree isn't one of the system's sidebars, which are as
/// tall as the window, and would push the projects' tabs to their right.
final class ProjectSplitViewController: NSSplitViewController {
    let pane: FileTreePane
    var onTreeChange: (() -> Void)?
    private var isPlaced = false

    init(tree: FileTreePane) {
        pane = tree
        super.init(nibName: nil, bundle: nil)
        splitView.dividerStyle = .thin
        let item = NSSplitViewItem(viewController: pane)
        item.minimumThickness = 150
        item.maximumThickness = 600
        item.canCollapse = true
        item.holdingPriority = .defaultLow + 10
        addSplitViewItem(item)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    func add(_ content: NSViewController) {
        let item = NSSplitViewItem(viewController: content)
        item.minimumThickness = 300
        addSplitViewItem(item)
    }

    private var treeItem: NSSplitViewItem {
        splitViewItems[0]
    }

    // Its width can only be set once the window has its size, and it's set before the window is drawn.
    override func viewWillAppear() {
        super.viewWillAppear()
        if !isPlaced {
            placeTree()
        }
    }

    // A hidden tree gets its width first too, or it would come back at its narrowest.
    private func placeTree() {
        let state = pane.state
        view.layoutSubtreeIfNeeded()
        splitView.setPosition(state.width, ofDividerAt: 0)
        treeItem.isCollapsed = state.isCollapsed
        isPlaced = true
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        guard isPlaced else {
            return
        }
        pane.state.isCollapsed = treeItem.isCollapsed
        if !treeItem.isCollapsed, pane.view.frame.width >= treeItem.minimumThickness {
            pane.state.width = pane.view.frame.width
        }
        onTreeChange?()
    }

    var isTreeHidden: Bool {
        treeItem.isCollapsed
    }

    var treeHasKeyboard: Bool {
        (view.window?.firstResponder as? NSView)?.isDescendant(of: pane.view) == true
    }

    func toggleTree() {
        treeItem.animator().isCollapsed.toggle()
    }

    func focusTree() {
        if treeItem.isCollapsed {
            treeItem.animator().isCollapsed = false
        }
        let outline = pane.outline
        view.window?.makeFirstResponder(outline)
        if outline.selectedRow < 0, outline.numberOfRows > 0 {
            outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }
}
#endif
