#if os(macOS)
import AppKit
import TransomCore

extension FileTab {
    /// One that's newly opened, which shows what the settings say that files of its kind open in.
    static func opening(
        _ path: String, in workspace: Workspace, at position: EditorPosition? = nil, isPinned: Bool = false
    ) -> FileTab {
        let tab = FileTab(
            path, in: workspace, at: position, isPinned: isPinned, showing: FilePreview.firstMode(for: path)
        )
        tab.isInFirstMode = true
        return tab
    }

    var canPreview: Bool {
        file?.hasText == true && FilePreview.isPossible(path)
    }

    /// What the file can be shown as.
    var previewModes: [PreviewMode] {
        canPreview ? FilePreview.modes(for: path) : []
    }

    /// Shows the code, what it draws, or both.
    func show(_ mode: PreviewMode) {
        guard mode != previewMode, mode == .code || previewModes.contains(mode) else {
            return
        }
        stopComparing()
        switchPreview(to: mode)
        part?.tabChanged(self)
        focus()
    }

    /// Goes to a heading of a Markdown file, or something else with a name, which only its preview knows.
    func showPreview(at name: String) {
        guard canPreview else {
            return
        }
        if previewMode == .code {
            show(.preview)
        }
        (preview as? MarkdownFilePreview)?.go(to: name)
    }

    /// For a place in the code, which a preview by itself has no lines for.
    func showCode() {
        guard !previewMode.hasCode else {
            return
        }
        if editor == nil {
            previewMode = .code
        } else {
            switchPreview(to: .code)
            if isInFront, part?.isActive == true {
                focus()
            }
        }
        part?.tabChanged(self)
    }

    func switchPreview(to mode: PreviewMode) {
        content?.removeFromSuperview()
        let wasEditing = previewMode == .editing
        let top = previewMode == .code ? editor.map(\.topSource) : (preview as? MarkdownFilePreview)?.topSource
        previewMode = mode
        isInFirstMode = false
        if wasEditing != (mode == .editing) {
            preview = nil
        }
        arrangePreview()
        if part?.front === self {
            part?.show(self)
        }
        if mode == .editing, let top {
            (preview as? MarkdownFilePreview)?.start(at: top)
        } else if wasEditing, mode.hasCode, let editor {
            editor.layoutSubtreeIfNeeded()
            // It followed the cursor sideways while it had no room of its own.
            editor.scroll(by: CGSize(width: -editor.scrollView.contentView.bounds.minX, height: 0))
            editor.canvas.didMoveSelection(isFarAway: true)
        }
    }

    func arrangePreview() {
        guard let editor, let file, previewMode != .code, canPreview else {
            editor?.removeFromSuperview()
            preview = nil
            return
        }
        let preview = preview ?? FilePreview.make(for: self, file)
        self.preview = preview
        preview.onFocus = { [weak self] in
            self?.part?.becomeActive()
        }
        preview.onZoom = { [weak self] in
            self?.moved()
        }
        editor.removeFromSuperview()
        preview.arrange(beside: previewMode == .both ? editor : nil)
    }
}

private extension EditorView {
    /// Where in the file the top line starts, in bytes.
    var topSource: Int {
        Int(canvas.document.startOf(canvas.textView.topLine()).value)
    }
}

extension EditorArea {
    /// Opens a file at a name in it, as a link to it says: a line, or a heading of a Markdown file.
    func open(_ path: String, showing name: String?) {
        let tab = open(path)
        guard let name else {
            return
        }
        if let line = MarkdownLink.line(name) {
            tab.showCode()
            tab.go(to: EditorPosition(anchor: .init(line: line), head: .init(line: line), topLine: max(line - 8, 0)))
        } else {
            tab.showPreview(at: name)
        }
    }
}
#endif
