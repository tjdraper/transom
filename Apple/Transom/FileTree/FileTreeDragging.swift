#if os(macOS)
import AppKit

nonisolated extension NSPasteboard.PasteboardType {
    static let transomTreePath = NSPasteboard.PasteboardType("transom.tree-path")
    /// The same, only for a file, which an editor can open.
    static let transomTreeFile = NSPasteboard.PasteboardType("transom.tree-file")
    /// The path with its runner, for the trees of other projects.
    static let transomTreeItem = NSPasteboard.PasteboardType("transom.tree-item")
}

/// Dragging files from one folder to another, which moves them, or copies them with Option held, or to an
/// editor, which opens them. Files from anywhere else are copied, and so are the tree's in another app.
extension FileTreePane {
    func outlineView(_: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let item = item as? TreeItem, item.isUsable else {
            return nil
        }
        // Another app would get what's in a folder that's dragged too a second time. Every row that's selected
        // is dragged when one of them is.
        let isAlone = !outline.isRowSelected(outline.row(forItem: item))
        let isOutermost = isAlone || outermost(chosenInOutline).contains { $0 === item }
        if project.runner.isThisMac || !isOutermost || !FileName.isUsable(item.name) {
            return item.pasteboardItem(on: project.runner, withFile: isOutermost)
        }
        return TreeFilePromise.make(for: item, in: project, over: view.window)
    }

    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?,
        proposedChildIndex _: Int
    ) -> NSDragOperation {
        let isMoving = isMoving(info)
        guard project.runner.isConnected, isMoving || canCopy(info) else {
            return []
        }
        var target = item as? TreeItem
        // Dropping on a file means into its folder, and so does dropping between two.
        if let file = target, !file.isFolder {
            target = outlineView.parent(forItem: file) as? TreeItem
        }
        outlineView.setDropItem(target, dropChildIndex: NSOutlineViewDropOnItemIndex)
        guard isMoving else {
            return .copy
        }
        return moves(info, into: target ?? root).isEmpty ? [] : .move
    }

    func outlineView(
        _: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex _: Int
    ) -> Bool {
        let folder = (item as? TreeItem) ?? root
        guard isMoving(info) else {
            return take(info.draggingPasteboard, into: folder.path)
        }
        let moves = moves(info, into: folder)
        guard !moves.isEmpty else {
            return false
        }
        run(String(localized: "Not everything could be moved")) { [self] in
            for move in moves {
                try await FileOperations(project: project).move(move.from, to: move.to)
            }
        }
        return true
    }

    /// The files being dragged from the tree of the project, without any folders among them.
    static func files(in info: any NSDraggingInfo, from workspace: Workspace) -> [String] {
        guard let source = info.draggingSource as? FileTreeOutline,
              (source.delegate as? FileTreePane)?.project === workspace else {
            return []
        }
        return (info.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: .transomTreeFile) }
    }

    private func isMoving(_ info: any NSDraggingInfo) -> Bool {
        isOwnDrag(info) && !info.draggingSourceOperationMask.isDisjoint(with: [.move, .generic])
    }

    private func canCopy(_ info: any NSDraggingInfo) -> Bool {
        info.draggingSourceOperationMask.contains(.copy) && IncomingFiles.areOn(info.draggingPasteboard)
    }

    /// Copies what's on a pasteboard into a folder, and shows the first of it. False when there's nothing.
    func take(_ pasteboard: NSPasteboard, into folder: String) -> Bool {
        let runners = (NSApp.delegate as? AppDelegate)?.runners.all ?? [project.runner]
        guard let files = IncomingFiles(on: pasteboard, runners: runners) else {
            return false
        }
        Task {
            if let first = await project.take(files, into: folder, over: view.window).first {
                reveal(first)
            }
        }
        return true
    }

    private func isOwnDrag(_ info: any NSDraggingInfo) -> Bool {
        guard let source = info.draggingSource as? FileTreeOutline, let pane = source.delegate as? FileTreePane else {
            return false
        }
        return pane.project === project
    }

    private func moves(_ info: any NSDraggingInfo, into folder: TreeItem) -> [(from: String, to: String)] {
        let paths = (info.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: .transomTreePath) }
        return paths.filter { path in
            path != folder.path && !folder.path.isInside(path) && path.parentPath != folder.path
                && !paths.contains { path.isInside($0) }
        }
        .map { ($0, folder.path.appendingPathComponent($0.lastPathComponent)) }
    }
}
#endif
