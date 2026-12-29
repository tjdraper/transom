#if os(macOS)
import AppKit

extension NSPasteboard.PasteboardType {
    static let transomTreePath = NSPasteboard.PasteboardType("transom.tree-path")
}

/// Moving files by dragging them from one folder to another.
extension FileTreePane {
    func outlineView(_: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let item = item as? TreeItem, item.isUsable else {
            return nil
        }
        let dragged = NSPasteboardItem()
        dragged.setString(item.path, forType: .transomTreePath)
        // Other apps on this Mac can take the file itself.
        if project.runner.isThisMac {
            dragged.setString(URL(filePath: item.path).absoluteString, forType: .fileURL)
        }
        return dragged
    }

    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?,
        proposedChildIndex _: Int
    ) -> NSDragOperation {
        guard isOwnDrag(info), project.runner.isConnected else {
            return []
        }
        var target = item as? TreeItem
        // Dropping on a file means into its folder, and so does dropping between two.
        if let file = target, !file.isFolder {
            target = outlineView.parent(forItem: file) as? TreeItem
        }
        outlineView.setDropItem(target, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return moves(info, into: target ?? root).isEmpty ? [] : .move
    }

    func outlineView(
        _: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex _: Int
    ) -> Bool {
        let moves = moves(info, into: (item as? TreeItem) ?? root)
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
