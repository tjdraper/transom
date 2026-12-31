#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// One file in one part of a window. The same file can have a tab in several, which share its text and
/// its undo, and each have their own cursors and scroll position.
final class FileTab {
    let workspace: Workspace
    /// The part of a window it's in.
    weak var part: EditorPart?
    private(set) var file: OpenFile?
    private(set) var editor: EditorView?
    /// For a file that's an image or a PDF.
    private(set) var viewer: (any ZoomableView)?
    /// For a file that has a preview, while that shows.
    private(set) var preview: SVGPreview?
    private(set) var previewMode: PreviewMode
    /// While both versions of a file with conflicts show, in place of its editor.
    var comparison: ComparisonView?
    var isPinned: Bool

    // A tab opens its file the first time it's looked at, so a window that comes back with many is quick.
    private var waitingPath: String
    // Where to go once the text is here.
    private var waitingPosition: EditorPosition?
    // What to do there, for a place that has to be worked out from the text.
    private var arriving: ((EditorCanvas) -> Void)?
    // Whether its lines are on screen, and only the cursor has to wait.
    private var isShowingPosition = false
    fileprivate var wantsFocus = false
    // Whether it came back with its window, so whoever opened it has said to already.
    private let isReturning: Bool

    init(
        _ path: String, in workspace: Workspace, at position: EditorPosition? = nil, isPinned: Bool = false,
        showing previewMode: PreviewMode = .code, isReturning: Bool = false
    ) {
        self.workspace = workspace
        waitingPath = path
        waitingPosition = position
        self.isPinned = isPinned
        self.previewMode = previewMode
        self.isReturning = isReturning
    }

    var path: String {
        file?.path ?? waitingPath
    }

    var position: EditorPosition? {
        waitingPosition ?? editor?.position
    }

    var isUnsaved: Bool {
        file?.isUnsaved ?? workspace.unsaved.contains { $0.path.utf8.elementsEqual(waitingPath.utf8) }
    }

    /// What it shows, once there's something to.
    var content: NSView? {
        comparison ?? preview ?? editor ?? viewer
    }

    /// What takes the keyboard.
    var keyView: NSView? {
        if let comparison {
            return comparison
        }
        if previewMode == .preview, let preview {
            return preview.picture
        }
        return editor?.canvas ?? (viewer as? PDFTabView)?.pages ?? viewer
    }

    /// What the zoom commands work on.
    var zoomable: (any ZoomableView)? {
        comparison == nil ? preview?.picture ?? viewer : nil
    }

    /// What the commands about finding work on.
    var finding: (any Finding)? {
        if comparison != nil || (previewMode == .preview && preview != nil) {
            return nil
        }
        return editor?.finding ?? (viewer as? PDFTabView)?.finding
    }

    var window: NSWindow? {
        part?.window
    }

    /// Whether it's the tab its part shows, in a window that's on screen.
    var isInFront: Bool {
        part?.front === self && window?.isVisible == true
    }

    var isActive: Bool {
        isInFront && window?.isKeyWindow == true && part?.isActive == true
    }

    func open() {
        guard file == nil else {
            return
        }
        let file = workspace.runner.files.open(
            waitingPath, for: self, on: workspace.runner, isAsked: isReturning
        )
        self.file = file
        if file.hasText {
            makeEditor()
        } else {
            showPicture()
        }
    }

    func close() {
        waitingPosition = position
        waitingPath = path
        content?.removeFromSuperview()
        comparison = nil
        editor = nil
        viewer = nil
        preview = nil
        file?.leave(self)
        file = nil
    }

    /// Shows a file that turned out to be this one under another path.
    func move(to other: OpenFile) {
        close()
        waitingPath = other.path
        if let part, part.tabs.contains(where: { $0 !== self && $0.file === other }) {
            part.replaceWithTwin(self, of: other)
            return
        }
        if part?.front === self {
            open()
            part?.show(self)
        }
        part?.tabChanged(self)
    }

    /// Takes note that its file was moved, when it isn't open yet. An open one says so itself.
    func moved(_ source: String, to destination: String) {
        if file == nil, let moved = waitingPath.moved(from: source, to: destination) {
            waitingPath = moved
            part?.tabChanged(self)
        } else if let file, !file.hasText, file.refusal != nil || file.picture != nil,
                  let moved = path.moved(from: source, to: destination) {
            // The runner isn't following it, so nothing else says so.
            close()
            waitingPath = moved
            if let part, part.front === self {
                open()
                part.show(self)
            }
            part?.tabChanged(self)
        }
    }

    // MARK: What the file says

    func textChanged() {
        if editor == nil, file?.hasText == true, part?.front === self {
            makeEditor()
        } else {
            editor?.textChanged()
            preview?.drawIfNeeded()
            comparison?.update()
        }
        part?.cursorMoved(in: self)
    }

    /// Shows what changed while nobody was looking.
    func cameBack() {
        editor?.refreshIfStale()
        // Nothing says when a file that isn't text changes, so it's looked at each time.
        file?.picture?.load()
    }

    func statusChanged() {
        showPicture()
        comparison?.update()
        if preview != nil, !canPreview {
            switchPreview(to: .code)
        }
        part?.tabChanged(self)
    }

    /// Holds on to where it is while the whole text is replaced.
    func keepPosition() {
        waitingPosition = position
    }

    /// Goes back to where it was. While the text is arriving, that's only the lines on screen, so they come
    /// first.
    func showPosition() {
        guard let position = waitingPosition, let editor, let file, !file.isReady else {
            return
        }
        isShowingPosition = true
        editor.canvas.textView.showTop(of: position)
        editor.refresh()
    }

    func restorePosition() {
        guard let position = waitingPosition, let editor, let file, file.isReady else {
            return
        }
        waitingPosition = nil
        let textView = editor.canvas.textView
        if !isShowingPosition {
            textView.restore(position, in: file.document)
        } else if textView.primarySelection().head.value == 0 {
            // Someone may have scrolled or clicked since.
            textView.restoreSelection(of: position, in: file.document)
        }
        isShowingPosition = false
        editor.refresh()
        arrive()
    }

    /// Goes to about a line, and selects something there once all of the text is here.
    func go(near line: Int64, _ select: @escaping (EditorCanvas) -> Void) {
        arriving = select
        if file?.isReady == true, editor != nil {
            arrive()
            return
        }
        let linesAbove: Int64 = 8
        let place = EditorPosition.Place(line: line)
        go(to: EditorPosition(anchor: place, head: place, topLine: max(line - linesAbove, 0)))
    }

    /// How far to scroll depends on the editor's size, so this waits until it has one.
    private func arrive() {
        guard file?.isReady == true, let editor, editor.superview != nil, let select = arriving.take() else {
            return
        }
        editor.layoutSubtreeIfNeeded()
        select(editor.canvas)
        editor.canvas.didMoveSelection(isFarAway: true)
    }

    func go(to position: EditorPosition) {
        waitingPosition = position
        isShowingPosition = false
        showPosition()
        restorePosition()
    }

    // MARK: The editor

    private func makeEditor() {
        guard let file else {
            return
        }
        viewer?.removeFromSuperview()
        viewer = nil
        let editor = EditorView(file: file)
        self.editor = editor
        editor.onMove = { [weak self] in
            guard let self else {
                return
            }
            preview?.drawIfNeeded()
            moved()
        }
        editor.onFocus = { [weak self] in
            self?.part?.becomeActive()
        }
        showPosition()
        restorePosition()
        arrangePreview()
        part?.show(self)
        arrive()
        if wantsFocus {
            focus()
        }
    }

    /// Gives its editor the keyboard, once there is one.
    func focus() {
        guard let keyView, let window else {
            wantsFocus = true
            return
        }
        wantsFocus = false
        window.makeFirstResponder(keyView)
    }
}

// MARK: - An image or a PDF

extension FileTab {
    fileprivate func showPicture() {
        guard editor == nil, let picture = file?.picture, picture.isShown else {
            return
        }
        switch (picture.state, viewer) {
        case let (.shown(shown), view as PictureView):
            view.show(shown)
            return
        case let (.pdf(file), view as PDFTabView):
            view.show(file)
            return
        default:
            break
        }
        guard part?.front === self else {
            return
        }
        // The file can have become another kind.
        viewer?.removeFromSuperview()
        viewer = makeViewer(picture.state)
        part?.show(self)
        if wantsFocus {
            focus()
        }
    }

    private func makeViewer(_ state: Picture.State) -> (any ZoomableView)? {
        let onFocus: () -> Void = { [weak self] in
            self?.part?.becomeActive()
        }
        let onMove: () -> Void = { [weak self] in
            self?.moved()
        }
        switch state {
        case let .shown(shown):
            let view = PictureView()
            view.show(shown)
            view.onFocus = onFocus
            view.onZoom = onMove
            return view
        case let .pdf(file):
            let view = PDFTabView(file)
            view.onFocus = onFocus
            view.onZoom = onMove
            view.onMove = onMove
            return view
        case .loading, .notShowable, .failed:
            return nil
        }
    }

    fileprivate func moved() {
        part?.cursorMoved(in: self)
    }
}

// MARK: - A preview

extension FileTab {
    var canPreview: Bool {
        file?.hasText == true && path.lowercased().hasSuffix(".svg")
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

    fileprivate func switchPreview(to mode: PreviewMode) {
        content?.removeFromSuperview()
        previewMode = mode
        arrangePreview()
        if part?.front === self {
            part?.show(self)
        }
    }

    fileprivate func arrangePreview() {
        guard let editor, let file, previewMode != .code, canPreview else {
            editor?.removeFromSuperview()
            preview = nil
            return
        }
        let preview = preview ?? SVGPreview(of: file)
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
#endif
