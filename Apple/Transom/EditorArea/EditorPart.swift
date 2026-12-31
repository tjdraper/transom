#if os(macOS)
import AppKit
import TransomKit

/// Part of a window's editors: a bar of tabs, and the file of the one in front.
class EditorPart: NSView {
    private static let smallestSize = NSSize(width: 160, height: 110)

    let workspace: Workspace
    weak var area: EditorArea?
    private(set) var tabs: [FileTab] = []
    private(set) var front: FileTab?
    let tabBar = FileTabBar()
    let breadcrumbs = BreadcrumbBar()
    private let changeBar = FileChangeBar()
    private let notice = EditorNotice()
    private let dropMark = EditorDropMark()

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init(frame: .zero)
        tabBar.part = self
        breadcrumbs.part = self
        changeBar.part = self
        addSubview(notice)
        addSubview(changeBar)
        addSubview(breadcrumbs)
        addSubview(tabBar)
        registerForDraggedTypes([.transomFileTab, .transomTreeFile, .transomTreeItem, .fileURL])
        notice.onTryAgain = { [weak self] in
            self?.front?.file?.tryAgain()
        }
        showNotice()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var isFlipped: Bool {
        true
    }

    var isActive: Bool {
        area?.active === self
    }

    override func layout() {
        super.layout()
        layOutContent()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        layOutContent()
    }

    private var barsHeight: CGFloat {
        tabs.isEmpty ? 0 : tabBarHeight + (showsBreadcrumbs ? BreadcrumbBar.height : 0)
    }

    /// 0 for a part without one.
    var tabBarHeight: CGFloat {
        FileTabBar.height
    }

    /// What it says before a file is open in it.
    var emptyText: String {
        String(localized: "No file is open.")
    }

    private var contentFrame: NSRect {
        let top = barsHeight + (changeBar.isNeeded ? FileChangeBar.height : 0)
        return NSRect(x: 0, y: top, width: bounds.width, height: max(bounds.height - top, 0))
    }

    private var showsBreadcrumbs: Bool {
        !tabs.isEmpty && Settings.shared.display[.breadcrumbs]
    }

    /// Shows files as the settings have it now.
    func displayChanged() {
        layOutContent()
        breadcrumbs.needsDisplay = true
        tabBar.update()
        for tab in tabs {
            tab.editor?.displayChanged()
            tab.preview?.displayChanged()
            tab.comparison?.displayChanged()
        }
    }

    private func layOutContent() {
        breadcrumbs.isHidden = !showsBreadcrumbs
        breadcrumbs.frame = NSRect(x: 0, y: tabBarHeight, width: bounds.width, height: BreadcrumbBar.height)
        changeBar.isHidden = !changeBar.isNeeded
        changeBar.frame = NSRect(x: 0, y: barsHeight, width: bounds.width, height: FileChangeBar.height)
        tabBar.isHidden = tabs.isEmpty || tabBarHeight == 0
        tabBar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: tabBarHeight)
        notice.frame = contentFrame
        front?.content?.frame = contentFrame
        dropMark.frame = dropMark.edge?.half(of: contentFrame) ?? contentFrame
    }

    // MARK: Tabs

    func tab(showing path: String) -> FileTab? {
        tabs.first { $0.path.utf8.elementsEqual(path.utf8) }
    }

    /// The keys that go to a tab now, when its part is the one they work in and they're wanted on tabs.
    func shortcut(ofTabAt index: Int) -> Shortcut? {
        guard isActive, Settings.shared.display[.tabShortcuts] else {
            return nil
        }
        return Command.showingFileTab(at: index, of: tabs.count)?.shortcuts.first
    }

    private var pinnedCount: Int {
        tabs.prefix(while: \.isPinned).count
    }

    /// Puts a tab in, after the one in front unless a place is given. Pinned tabs stay before the others.
    func insert(_ tab: FileTab, at index: Int? = nil) {
        let wanted = index ?? front.flatMap(index(of:)).map { $0 + 1 } ?? tabs.count
        let pinned = pinnedCount
        tab.part = self
        tabs.insert(tab, at: tab.isPinned ? min(wanted, pinned) : max(wanted, pinned))
        tabsChanged()
    }

    func index(of tab: FileTab) -> Int? {
        tabs.firstIndex { $0 === tab }
    }

    func move(_ tab: FileTab, to index: Int) {
        guard let from = self.index(of: tab) else {
            return
        }
        tabs.remove(at: from)
        insert(tab, at: index > from ? index - 1 : index)
    }

    func setPinned(_ isPinned: Bool, _ tab: FileTab) {
        guard let from = index(of: tab), tab.isPinned != isPinned else {
            return
        }
        tab.isPinned = isPinned
        tabs.remove(at: from)
        insert(tab, at: pinnedCount)
    }

    /// Takes a tab out, still open, and shows the one that was after it. The part goes with its last one.
    func take(_ tab: FileTab) {
        guard let index = index(of: tab) else {
            return
        }
        tabs.remove(at: index)
        tab.part = nil
        if front === tab {
            tab.content?.removeFromSuperview()
            front = nil
            if !tabs.isEmpty {
                show(tabs[min(index, tabs.count - 1)])
            }
        }
        tabsChanged()
        if tabs.isEmpty {
            updateChangeBar(isSameTab: false)
            showNotice()
            area?.emptied(self)
        }
    }

    /// Leaves the tab that already has `file` instead of a second one.
    func replaceWithTwin(_ tab: FileTab, of file: OpenFile) {
        let wasInFront = front === tab
        take(tab)
        if wasInFront, let twin = tabs.first(where: { $0.file === file }) {
            show(twin)
        }
    }

    /// Brings a tab forward.
    func show(_ tab: FileTab) {
        if front !== tab {
            let hadFocus = front?.keyView.map { window?.firstResponder === $0 } ?? false
            front?.content?.removeFromSuperview()
            front = tab
            tab.open()
            tab.file?.picture?.load()
            if hadFocus {
                tab.focus()
            }
            updateChangeBar(isSameTab: false)
            tabBar.showFront()
            breadcrumbs.update()
            area?.frontChanged(in: self)
        }
        if let content = tab.content, content.superview !== self {
            content.frame = contentFrame
            addSubview(content, positioned: .above, relativeTo: notice)
            tab.editor?.refresh()
        }
        showNotice()
    }

    func focus() {
        becomeActive()
        front?.focus()
    }

    func becomeActive() {
        area?.activate(self)
    }

    /// Opens another file from this one, such as one beside it.
    func open(_ path: String) {
        becomeActive()
        area?.open(path)
    }

    // MARK: What the tabs say

    private func tabsChanged() {
        tabBar.reload()
        layOutContent()
        area?.tabsChanged()
    }

    func tabChanged(_ tab: FileTab) {
        tabBar.update()
        if tab === front {
            breadcrumbs.update()
            showNotice()
            updateChangeBar(isSameTab: true)
        }
        area?.changed(tab)
    }

    func cursorMoved(in tab: FileTab) {
        if tab === front {
            area?.cursorMoved(in: self)
        }
    }

    private func showNotice() {
        guard let front else {
            notice.show(emptyText, canTryAgain: false)
            return
        }
        if let picture = front.file?.picture, front.content == nil {
            notice.show(picture, of: front)
            return
        }
        // Once there's text to show, the status bar says what's wrong.
        let refusal = front.editor == nil ? front.file?.refusal : nil
        notice.show(refusal?.text ?? "", canTryAgain: refusal?.canTryAgain ?? false)
    }

}

// MARK: - Dropping a tab, or files from the tree or elsewhere

extension EditorPart {
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if !FileTreePane.files(in: sender, from: workspace).isEmpty {
            showDropMark(edge(at: convert(sender.draggingLocation, from: nil)), isShown: true)
            return .generic
        }
        if let outside = OutsideDrop(sender, on: workspace) {
            let edge = outside.belongsHere ? edge(at: convert(sender.draggingLocation, from: nil)) : nil
            showDropMark(edge, isShown: true)
            return outside.operation
        }
        guard let tab = FileTabDrag.tab(from: sender), tab.workspace === workspace else {
            return []
        }
        let edge = edge(at: convert(sender.draggingLocation, from: nil))
        let copies = FileTabDrag.isCopying(sender)
        // Its own place already.
        guard edge != nil || tab.part !== self || copies else {
            showDropMark(nil, isShown: false)
            return .generic
        }
        showDropMark(edge, isShown: true)
        return copies ? .copy : .move
    }

    override func draggingExited(_: (any NSDraggingInfo)?) {
        showDropMark(nil, isShown: false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        showDropMark(nil, isShown: false)
        let files = FileTreePane.files(in: sender, from: workspace)
        if !files.isEmpty {
            area?.drop(files, on: self, at: edge(at: convert(sender.draggingLocation, from: nil)))
            return true
        }
        if let outside = OutsideDrop(sender, on: workspace) {
            outside.open(in: self, at: edge(at: convert(sender.draggingLocation, from: nil)))
            return true
        }
        guard let tab = FileTabDrag.tab(from: sender), tab.workspace === workspace, let area else {
            return false
        }
        let edge = edge(at: convert(sender.draggingLocation, from: nil))
        area.drop(tab, on: self, at: edge, copies: FileTabDrag.isCopying(sender))
        return true
    }

    private func edge(at point: NSPoint) -> EditorEdge? {
        // Splitting an empty part would only leave it empty beside the new one.
        guard !tabs.isEmpty else {
            return nil
        }
        return EditorEdge.near(point, in: contentFrame).flatMap { hasRoomToSplit(to: $0) ? $0 : nil }
    }

    private func showDropMark(_ edge: EditorEdge?, isShown: Bool) {
        guard isShown else {
            dropMark.removeFromSuperview()
            return
        }
        dropMark.edge = edge
        dropMark.frame = edge?.half(of: contentFrame) ?? contentFrame
        if dropMark.superview == nil {
            addSubview(dropMark, positioned: .above, relativeTo: nil)
        }
    }
}

// MARK: - Room to split

extension EditorPart {
    /// The least room a part needs, or a split of several.
    static func smallest(_ view: NSView, isWidth: Bool) -> CGFloat {
        guard let split = view as? EditorSplit else {
            return isWidth ? smallestSize.width : smallestSize.height
        }
        let each = split.arrangedSubviews.map { smallest($0, isWidth: isWidth) }
        guard split.isSideBySide == isWidth else {
            return each.max() ?? 0
        }
        return each.reduce(0, +) + split.dividerThickness * CGFloat(each.count - 1)
    }

    func hasRoomToSplit(to edge: EditorEdge) -> Bool {
        edge.isSideBySide
            ? bounds.width >= 2 * Self.smallestSize.width : bounds.height >= 2 * Self.smallestSize.height
    }
}

// MARK: - The bar about a change from elsewhere

extension EditorPart {
    /// Says what else changed about the file in front. The text stays where it is on screen when the bar comes or
    /// goes, for whoever is typing in it.
    fileprivate func updateChangeBar(isSameTab: Bool) {
        let wasNeeded = changeBar.isNeeded
        changeBar.show(front)
        guard changeBar.isNeeded != wasNeeded else {
            return
        }
        layOutContent()
        if isSameTab, let editor = front?.editor, editor.superview === self {
            editor.layoutSubtreeIfNeeded()
            editor.scroll(by: CGSize(width: 0, height: wasNeeded ? -FileChangeBar.height : FileChangeBar.height))
        }
    }

    /// Draws the eye to the bar over the editor.
    func pointOutChange() {
        changeBar.flash()
    }
}
#endif
