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
    var isPinned: Bool

    // A tab opens its file the first time it's looked at, so a window that comes back with many is quick.
    private var waitingPath: String
    // Where to go once the text is here.
    private var waitingPosition: EditorPosition?
    private var wantsFocus = false

    init(_ path: String, in project: OpenProject, at position: EditorPosition? = nil, isPinned: Bool = false) {
        self.project = project
        waitingPath = path
        waitingPosition = position
        self.isPinned = isPinned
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
        let file = project.runner.files.open(waitingPath, for: self, on: project.runner)
        self.file = file
        if file.hasText {
            makeEditor()
        }
    }

    func close() {
        waitingPosition = position
        waitingPath = path
        editor?.removeFromSuperview()
        editor = nil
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

    func statusChanged() {
        part?.tabChanged(self)
    }

    /// Holds on to where it is while the whole text is replaced.
    func keepPosition() {
        waitingPosition = position
    }

    func restorePosition() {
        guard let position = waitingPosition, let editor, let file, file.isReady else {
            return
        }
        waitingPosition = nil
        editor.canvas.textView.restore(position, in: file.document)
        editor.refresh()
    }

    func go(to position: EditorPosition) {
        waitingPosition = position
        restorePosition()
    }

    // MARK: The editor

    private func makeEditor() {
        guard let file else {
            return
        }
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
        restorePosition()
        part?.show(self)
        if wantsFocus {
            focus()
        }
    }

    /// Gives its editor the keyboard, once there is one.
    func focus() {
        guard let editor, let window else {
            wantsFocus = true
            return
        }
        wantsFocus = false
        window.makeFirstResponder(editor.canvas)
    }
}
#endif
