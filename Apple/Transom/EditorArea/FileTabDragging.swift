#if os(macOS)
import AppKit

extension NSPasteboard.PasteboardType {
    static let transomFileTab = NSPasteboard.PasteboardType("transom.file-tab")
}

/// A file's tab being dragged. It can go anywhere in its own project's windows, or out to a new one.
enum FileTabDrag {
    static func tab(from info: any NSDraggingInfo) -> FileTab? {
        (info.draggingSource as? FileTabView)?.tab
    }

    /// Holding Option leaves the tab where it was, and opens the file in both places.
    static func isCopying(_ info: any NSDraggingInfo) -> Bool {
        info.draggingSourceOperationMask == .copy
    }
}

extension FileTabView: NSDraggingSource {
    func draggingSession(
        _: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy, .generic] : []
    }

    func draggingSession(_: NSDraggingSession, movedTo point: NSPoint) {
        dragged(to: point)
    }

    func draggingSession(
        _: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation
    ) {
        endedDragging()
        // Pressing Escape ends it with the button still down.
        let isCancelled = NSEvent.pressedMouseButtons & 1 == 1
        if operation.isEmpty, !isCancelled {
            ProjectWindows.shared.moveToNewWindow(tab, at: point)
        }
    }
}

/// A tab's own menu. Its commands are about that tab, which might not be the one in front.
nonisolated final class FileTabMenu: NSMenu {
    @MainActor private(set) weak var tab: FileTab?

    @MainActor
    static func make(for tab: FileTab) -> NSMenu? {
        guard let controller = tab.window?.windowController as? EditorWindowController else {
            return nil
        }
        let menu = FileTabMenu()
        menu.tab = tab
        MainMenu.fill(menu, withContextMenu: .fileTab)
        for item in menu.items {
            item.target = controller
        }
        return menu
    }
}
#endif
