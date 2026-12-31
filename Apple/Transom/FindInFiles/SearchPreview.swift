#if os(macOS)
import AppKit

/// Shows the file of the selected result, beside the list. It's an editor like any other, with only one file.
final class SearchPreview: EditorPart {
    weak var panel: SearchPanel?

    override init(workspace: Workspace) {
        super.init(workspace: workspace)
        // It has no tabs to take one.
        unregisterDraggedTypes()
    }

    override var isActive: Bool {
        panel?.isPreviewUsed == true
    }

    override var tabBarHeight: CGFloat {
        0
    }

    override var emptyText: String {
        String(localized: "Select a result to see it here.")
    }

    /// The tab with a file, in place of the one before it.
    func tab(for path: String) -> FileTab {
        if let front, front.path.utf8.elementsEqual(path.utf8) {
            return front
        }
        let old = front
        let new = FileTab(path, in: workspace)
        insert(new)
        show(new)
        if let old {
            close(old)
        }
        return new
    }

    func empty() {
        front.map(close)
    }

    private func close(_ tab: FileTab) {
        take(tab)
        tab.close()
    }

    override func becomeActive() {
        panel?.previewUsed()
    }

    override func open(_ path: String) {
        panel?.openInEditors(path)
    }

    override func tabChanged(_ tab: FileTab) {
        super.tabChanged(tab)
        panel?.controller?.changed(tab)
    }

    override func cursorMoved(in tab: FileTab) {
        if isActive, tab === front {
            panel?.controller?.cursorMoved()
        }
    }
}
#endif
