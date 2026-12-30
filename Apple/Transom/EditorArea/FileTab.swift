#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// One file in one part of a window. The same file can have a tab in several, which share its text and
/// its undo, and each have their own cursors and scroll position.
final class FileTab {
    let project: OpenProject
    /// The part of a window it's in.
    weak var part: EditorPart?
    private(set) var file: OpenFile?
    private(set) var editor: EditorView?
    /// For a file that's an image.
    private(set) var pictureView: PictureView?
    var isPinned: Bool

    // A tab opens its file the first time it's looked at, so a window that comes back with many is quick.
    private var waitingPath: String
    // Where to go once the text is here.
    private var waitingPosition: EditorPosition?
    // Whether its lines are on screen, and only the cursor has to wait.
    private var isShowingPosition = false
    private var wantsFocus = false
    // Whether it came back with its window, so whoever opened it has said to already.
    private let isReturning: Bool

    init(
        _ path: String, in project: OpenProject, at position: EditorPosition? = nil, isPinned: Bool = false,
        isReturning: Bool = false
    ) {
        self.project = project
        waitingPath = path
        waitingPosition = position
        self.isPinned = isPinned
        self.isReturning = isReturning
    }

    var path: String {
        file?.path ?? waitingPath
    }

    var position: EditorPosition? {
        waitingPosition ?? editor?.position
    }

    var isUnsaved: Bool {
        file?.isUnsaved ?? project.unsaved.contains { $0.path.utf8.elementsEqual(waitingPath.utf8) }
    }

    /// What it shows, once there's something to.
    var content: NSView? {
        editor ?? pictureView
    }

    /// What takes the keyboard.
    var keyView: NSView? {
        editor?.canvas ?? pictureView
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
        let file = project.runner.files.open(
            waitingPath, for: self, on: project.runner, isAsked: isReturning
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
        editor = nil
        pictureView = nil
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
    }

    func go(to position: EditorPosition) {
        waitingPosition = position
        isShowingPosition = false
        showPosition()
        restorePosition()
    }

    // MARK: An image

    private func showPicture() {
        guard editor == nil, let shown = file?.picture?.shown else {
            return
        }
        if let pictureView {
            pictureView.show(shown)
            return
        }
        guard part?.front === self else {
            return
        }
        let view = PictureView(shown)
        pictureView = view
        view.onFocus = { [weak self] in
            self?.part?.becomeActive()
        }
        view.onZoom = { [weak self] in
            guard let self else {
                return
            }
            part?.cursorMoved(in: self)
        }
        part?.show(self)
        if wantsFocus {
            focus()
        }
    }

    // MARK: The editor

    private func makeEditor() {
        guard let file else {
            return
        }
        pictureView?.removeFromSuperview()
        pictureView = nil
        let editor = EditorView(file: file)
        self.editor = editor
        editor.onMove = { [weak self] in
            guard let self else {
                return
            }
            part?.cursorMoved(in: self)
        }
        editor.onFocus = { [weak self] in
            self?.part?.becomeActive()
        }
        showPosition()
        restorePosition()
        part?.show(self)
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
#endif
