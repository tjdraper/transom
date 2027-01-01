#if os(macOS)
import AppKit
import TransomKit

/// A project's file tree, in its window.
final class FileTreePane: NSViewController {
    let project: OpenProject
    var state: TreeState
    weak var window: ProjectWindowController?

    let outline = FileTreeOutline()
    private let scrollView = NSScrollView()
    private let notice = NSTextField(wrappingLabelWithString: "")
    private var isRestoring = false
    private var revealing: Task<Void, Never>?

    init(project: OpenProject, state: TreeState) {
        self.project = project
        self.state = state
        super.init(nibName: nil, bundle: nil)
        project.folders.add(self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    var root: TreeItem {
        project.folders.root
    }

    override func loadView() {
        let column = NSTableColumn(identifier: FileTreeCell.identifier)
        column.isEditable = false
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .sourceList
        outline.allowsMultipleSelection = true
        outline.autoresizesOutlineColumn = false
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(openClicked)
        outline.menu = MainMenu.contextMenu(of: .fileTree)
        outline.registerForDraggedTypes([.transomTreePath] + IncomingFiles.types)
        outline.setDraggingSourceOperationMask([.move, .generic, .copy], forLocal: true)
        outline.setDraggingSourceOperationMask(.copy, forLocal: false)
        outline.setAccessibilityLabel(String(localized: "Files"))

        scrollView.documentView = outline
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        notice.textColor = .secondaryLabelColor
        notice.alignment = .center
        notice.isHidden = true

        let container = NSView()
        for view in [scrollView, notice] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            notice.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 20),
            notice.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            notice.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
        ])
        view = container
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        outline.reloadData()
        restoreExpanded()
        updateNotice()
    }

    // MARK: What's selected

    /// The rows a command is about: the one that was clicked, or every selected one.
    var chosen: [TreeItem] {
        let clicked = outline.clickedRow
        let rows = clicked >= 0 && !outline.selectedRowIndexes.contains(clicked)
            ? IndexSet(integer: clicked) : outline.selectedRowIndexes
        return rows.compactMap { outline.item(atRow: $0) as? TreeItem }
    }

    var chosenInOutline: [TreeItem] {
        outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? TreeItem }
    }

    /// Where a new file goes, or a pasted one: the chosen folder, or the one the chosen file is in.
    var chosenFolder: String {
        guard let item = chosen.first else {
            return root.path
        }
        return item.isFolder ? item.path : item.path.parentPath
    }

    @objc private func openClicked() {
        guard outline.clickedRow >= 0 else {
            return
        }
        open(outline.item(atRow: outline.clickedRow) as? TreeItem)
    }

    /// The folders to search when the keyboard is in the tree: those that are selected, and those of selected files.
    /// Nil when nothing is, or the keyboard is elsewhere.
    var searchedFolders: (paths: [String], areIgnored: Bool)? {
        let items = chosenInOutline
        guard view.window?.firstResponder === outline, !items.isEmpty else {
            return nil
        }
        let root = project.project.path
        let paths = items.map { item in
            let folder = item.isFolder ? item.path : item.path.parentPath
            return folder.isInside(root) ? folder.relative(to: root) : ""
        }
        return (paths, items.contains(where: \.isIgnored))
    }

    func openSelected() {
        let items = chosen
        if items.count == 1 {
            open(items[0])
        } else {
            for item in items where !item.isFolder {
                open(item)
            }
        }
    }

    private func open(_ item: TreeItem?) {
        guard let item, item.isUsable else {
            NSSound.beep()
            return
        }
        if item.isFolder {
            if outline.isItemExpanded(item) {
                outline.collapseItem(item)
            } else {
                outline.expandItem(item)
            }
        } else {
            ProjectWindows.shared.open(item.path, in: project)
        }
    }

    // MARK: Following the open file

    /// Opens the folders on the way to a file, and selects it.
    func reveal(_ path: String) {
        revealing?.cancel()
        revealing = Task {
            guard let item = await project.folders.item(at: path), item !== root, !Task.isCancelled else {
                return
            }
            var folders: [TreeItem] = []
            var folder = path.parentPath
            while folder != root.path, let item = await project.folders.item(at: folder) {
                folders.append(item)
                folder = folder.parentPath
            }
            guard !Task.isCancelled else {
                return
            }
            for folder in folders.reversed() {
                outline.expandItem(folder)
            }
            let row = outline.row(forItem: item)
            guard row >= 0 else {
                return
            }
            if outline.selectedRowIndexes != IndexSet(integer: row) {
                outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            outline.scrollRowToVisible(row)
        }
    }

    // MARK: Restoring

    private func restoreExpanded() {
        let wanted = Set(state.expanded)
        guard !wanted.isEmpty else {
            return
        }
        isRestoring = true
        for item in root.children ?? [] {
            expand(item, among: wanted)
        }
        if let selected = state.selected {
            select(selected)
        }
        isRestoring = false
    }

    private func expand(_ item: TreeItem, among wanted: Set<String>) {
        guard item.isFolder, wanted.contains(item.path) else {
            return
        }
        outline.expandItem(item)
        for child in item.children ?? [] {
            expand(child, among: wanted)
        }
    }

    private func select(_ path: String) {
        let row = (0 ..< outline.numberOfRows).first { (outline.item(atRow: $0) as? TreeItem)?.path == path }
        if let row, outline.selectedRow < 0 {
            outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
    }

    private func remember() {
        window?.recordSoon()
    }

    func updateNotice() {
        let failure = project.failure ?? root.failure
        let text: String?
        if failure?.code == .notFound {
            text = String(localized: "This project is no longer on \(project.runner.name).")
        } else if let failure {
            text = FailureText.text(for: failure)
        } else if root.children == nil, !project.runner.isConnected {
            text = String(localized: "Waiting for \(project.runner.name)…")
        } else {
            text = nil
        }
        notice.stringValue = text ?? ""
        notice.isHidden = text == nil
        scrollView.isHidden = text != nil
    }
}

// MARK: - Showing folders

extension FileTreePane: FolderDisplay {
    func isExpanded(_ folder: TreeItem) -> Bool {
        folder === root || (isViewLoaded && outline.isItemExpanded(folder))
    }

    /// Changes the rows where they are, since reloading one would end a rename.
    func marksChanged(of items: [TreeItem]) {
        guard isViewLoaded else {
            return
        }
        for item in items {
            let row = outline.row(forItem: item)
            if row >= 0 {
                (outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileTreeCell)?.showMark(of: item)
            }
        }
    }

    func folderChanged(_ folder: TreeItem, from before: [TreeItem]) {
        updateNotice()
        guard isViewLoaded else {
            return
        }
        let parent: TreeItem? = folder === root ? nil : folder
        let after = folder.children ?? []
        let changes = after.difference(from: before) { $0 === $1 }
        outline.beginUpdates()
        for case let .remove(offset, _, _) in changes.removals.reversed() {
            outline.removeItems(at: IndexSet(integer: offset), inParent: parent, withAnimation: .effectFade)
        }
        for case let .insert(offset, _, _) in changes.insertions {
            outline.insertItems(at: IndexSet(integer: offset), inParent: parent, withAnimation: .effectGap)
        }
        outline.endUpdates()
        let rows = IndexSet(after.map(outline.row(forItem:)).filter { $0 >= 0 })
        if !rows.isEmpty {
            outline.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integer: 0))
        }
        // A folder that was open comes back open, both after a relaunch and when it's put back.
        let wanted = Set(state.expanded)
        isRestoring = true
        for case let .insert(_, item, _) in changes.insertions {
            expand(item, among: wanted)
        }
        if let selected = state.selected {
            select(selected)
        }
        isRestoring = false
    }
}

extension FileTreePane: NSOutlineViewDataSource {
    private func children(of item: Any?) -> [TreeItem] {
        ((item as? TreeItem) ?? root).children ?? []
    }

    func outlineView(_: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item).count
    }

    func outlineView(_: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        children(of: item)[index]
    }

    func outlineView(_: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? TreeItem)?.isFolder == true && (item as? TreeItem)?.isUsable == true
    }
}

extension FileTreePane: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, viewFor _: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? TreeItem else {
            return nil
        }
        let cell = outlineView.makeView(withIdentifier: FileTreeCell.identifier, owner: nil) as? FileTreeCell
            ?? FileTreeCell()
        cell.show(item)
        return cell
    }

    func outlineView(_: NSOutlineView, typeSelectStringFor _: NSTableColumn?, item: Any) -> String? {
        (item as? TreeItem)?.name
    }

    func outlineViewItemWillExpand(_ notification: Notification) {
        guard let folder = notification.userInfo?["NSObject"] as? TreeItem else {
            return
        }
        if !state.expanded.contains(folder.path) {
            state.expanded.append(folder.path)
            remember()
        }
        Task { await project.folders.follow(folder) }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let folder = notification.userInfo?["NSObject"] as? TreeItem else {
            return
        }
        state.expanded.removeAll { $0 == folder.path }
        remember()
        project.folders.unfollow(folder)
    }

    func outlineViewSelectionDidChange(_: Notification) {
        guard !isRestoring, outline.selectedRow >= 0 else {
            return
        }
        state.selected = (outline.item(atRow: outline.selectedRow) as? TreeItem)?.path
        remember()
    }
}
#endif
