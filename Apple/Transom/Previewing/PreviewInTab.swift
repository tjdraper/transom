#if os(macOS)
import AppKit

extension FileTab {
    var canPreview: Bool {
        file?.hasText == true && FilePreview.isPossible(path)
    }

    /// Shows the code, what it draws, or both.
    func show(_ mode: PreviewMode) {
        guard mode != previewMode, mode == .code || canPreview else {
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

    func switchPreview(to mode: PreviewMode) {
        content?.removeFromSuperview()
        previewMode = mode
        arrangePreview()
        if part?.front === self {
            part?.show(self)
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

extension EditorArea {
    /// Opens a file at a name in it, as a link to it says: a line, or a heading of a Markdown file.
    func open(_ path: String, showing name: String?) {
        let tab = open(path)
        guard let name else {
            return
        }
        if let line = MarkdownLink.line(name) {
            tab.go(to: EditorPosition(anchor: .init(line: line), head: .init(line: line), topLine: max(line - 8, 0)))
        } else {
            tab.showPreview(at: name)
        }
    }
}
#endif
