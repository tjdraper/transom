#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Has what's done in a preview change the file's own text, with the cursor and undo that its code has. The preview
/// never changes any text by itself, and only shows what came of it.
final class MarkdownEditing {
    /// Reading a file this long takes a small part of a frame, so there's no need to do it on another thread.
    private static let quickToRead: Int64 = 40000

    weak var preview: MarkdownFilePreview?
    let canvas: EditorCanvas
    private unowned let view: MarkdownEditingView
    /// While the text is being changed here, and what's on screen follows at the end.
    private(set) var isChanging = false
    /// While the selection on screen is made to follow the file's, and not the other way.
    private(set) var isShowing = false
    // Where the cursor was last, which says which way it's going.
    private var lastPlace = 0
    // The parts with marks that show.
    private var withMarks: Set<UUID> = []

    init(in view: MarkdownEditingView, with canvas: EditorCanvas) {
        self.view = view
        self.canvas = canvas
        view.editing = self
    }

    /// Whether the file can be shown, and so typed in.
    var canType: Bool {
        get { view.isEditable }
        set {
            if newValue != view.isEditable {
                view.isEditable = newValue
            }
        }
    }

    var cursor: Int {
        Int(canvas.textView.primarySelection().head.value)
    }

    private var text: NSString {
        view.string as NSString
    }

    // MARK: Changing the text

    /// Changes the file's text. `isUrgent` is for what the system asks about right after.
    func change(isUrgent: Bool = false, _ change: (transom.DocumentView) -> Void) {
        guard canType, let preview else {
            NSSound.beep()
            return
        }
        let document = canvas.document
        var wasCurrent = false
        var changes: [transom.TextChange] = []
        isChanging = true
        canvas.edit { textView in
            // What came from elsewhere was put in first, and may not be on screen.
            wasCurrent = preview.isCurrent
            let count = document.pendingChangeCount()
            change(textView)
            if document.pendingChangeCount() > count {
                changes = (count ..< document.pendingChangeCount()).map { document.pendingChange($0) }
            }
        }
        isChanging = false
        let isTaken = wasCurrent && !isUrgent && !changes.isEmpty && isShowingWhile {
            changes.allSatisfy { change in
                let range = Int(change.range.start.value) ..< Int(change.range.end.value)
                return preview.take(range, with: String(change.text))
            }
        }
        if isTaken {
            preview.tookChanges()
            showSelection(withMarks: false)
            preview.update()
        } else {
            follow(isUrgent: isUrgent)
        }
        view.scrollRangeToVisible(view.selectedRange())
    }

    /// Does one of the code's own commands.
    func run(_ action: Selector, from sender: Any? = nil) {
        guard canType else {
            NSSound.beep()
            return
        }
        isChanging = true
        NSApp.sendAction(action, to: canvas, from: sender)
        isChanging = false
        follow(isUrgent: false)
        view.scrollRangeToVisible(view.selectedRange())
    }

    private func follow(isUrgent: Bool) {
        if isUrgent || canvas.document.byteCount() < Self.quickToRead {
            preview?.readNow()
        } else {
            preview?.update()
        }
        showSelection()
    }

    private func isShowingWhile<Result>(_ change: () -> Result) -> Result {
        let before = isShowing
        isShowing = true
        defer { isShowing = before }
        return change()
    }

    /// Puts what was read on screen.
    func show(_ change: () -> Void) {
        isShowingWhile(change)
        showSelection()
    }

    // MARK: The selection

    /// Brings what's on screen up to date, for something that goes by where things are there.
    func settle() {
        if preview?.isCurrent == false {
            preview?.readNow()
        }
    }

    func showSelection(withMarks: Bool = true) {
        guard !isChanging, let preview, preview.isCurrent else {
            return
        }
        moveOntoScreen()
        let selection = canvas.textView.primarySelection()
        let anchor = Int(selection.anchor.value), head = Int(selection.head.value)
        let places = [anchor, head].map { preview.parts.place(ofSource: $0, in: text) }.sorted()
        let range = NSRange(location: places[0], length: places[1] - places[0])
        lastPlace = range.location
        if range != view.selectedRange() {
            isShowingWhile { view.setSelectedRange(range) }
        }
        if withMarks {
            showMarks(anchor, head)
        }
    }

    /// Moves the file's cursor to where it's seen, when it's in something that isn't on screen, such as the brackets of
    /// a task that has just become a box. What's typed next would go there too.
    private func moveOntoScreen() {
        guard let parts = preview?.parts, !canvas.textView.hasMarkedText(),
              canvas.textView.primarySelection().anchor == canvas.textView.primarySelection().head else {
            return
        }
        let shown = parts.place(ofSource: cursor, in: text)
        if let source = parts.source(at: shown, in: text), source != cursor {
            select(source ..< source)
        }
    }

    /// Takes the selection that was made on screen.
    func takeSelection() {
        guard let preview else {
            return
        }
        guard preview.isCurrent else {
            settle()
            showSelection()
            return
        }
        var range = view.selectedRange()
        if range.length == 0 {
            let isClick = NSApp.currentEvent.map { [.leftMouseDown, .leftMouseUp].contains($0.type) } == true
            let isForward = isClick || range.location >= lastPlace
            range.location = preview.parts.cursorPlace(near: range.location, isForward: isForward) ?? range.location
        }
        guard let start = preview.parts.source(at: range.location, in: text),
              let end = preview.parts.source(at: NSMaxRange(range), in: text) else {
            return
        }
        select(start ..< max(start, end))
        lastPlace = range.location
        if range.length == 0 {
            showSelection(withMarks: false)
        }
        showMarks(start, max(start, end))
        preview.cursorMoved()
    }

    private func select(_ range: Range<Int>) {
        isChanging = true
        canvas.select { $0.setSelection(.init(value: Int64(range.lowerBound)), .init(value: Int64(range.upperBound))) }
        isChanging = false
        preview?.onZoom?()
    }

    func selectAll() {
        select(0 ..< Int(canvas.document.byteCount()))
        settle()
        showSelection()
    }

    // MARK: Marks

    /// Shows the marks of what the cursor is in, and hides the others.
    private func showMarks(_ anchor: Int, _ head: Int) {
        guard let parts = preview?.parts, let storage = view.textStorage else {
            return
        }
        let here = Set([anchor, head].map { source in
            max(parts.sources.partitionPoint { $0 <= source } - 1, 0)
        })
        var changed: [(NSRange, isShown: Bool)] = []
        var stillShown: Set<UUID> = []
        for (index, part) in parts.parts.enumerated() where here.contains(index) || withMarks.contains(part.id) {
            for piece in part.pieces {
                guard let span = piece.span, piece.place.length > 0 else {
                    continue
                }
                let start = parts.sources[index]
                let isShown = transom.MarkdownPreview.showsMark(
                    .init(start: .init(value: Int64(span.lowerBound + start)),
                          end: .init(value: Int64(span.upperBound + start))),
                    .init(value: Int64(anchor)), .init(value: Int64(head))
                )
                let place = NSRange(location: piece.place.location + parts.places[index], length: piece.place.length)
                if isShown {
                    stillShown.insert(part.id)
                }
                if isShown == (storage.attribute(.markdownHidden, at: place.location, effectiveRange: nil) != nil) {
                    changed.append((place, isShown))
                }
            }
        }
        withMarks = stillShown
        guard !changed.isEmpty else {
            return
        }
        isShowingWhile {
            keepingLine {
                storage.beginEditing()
                changed.forEach { show($0.isShown, at: $0.0, in: storage) }
                storage.endEditing()
                view.settle()
            }
        }
    }

    private func show(_ isShown: Bool, at place: NSRange, in storage: NSTextStorage) {
        if isShown {
            storage.removeAttribute(.markdownHidden, range: place)
        } else {
            storage.addAttribute(.markdownHidden, value: true, range: place)
        }
        // What goes with it: the bullet it takes the place of, and the space after it.
        for (key, isWithMark, beside) in [
            (NSAttributedString.Key.markdownBullet, false, place.location - 1),
            (.markdownWithMark, true, NSMaxRange(place)),
        ] where beside >= 0 && beside < storage.length {
            var range = NSRange()
            guard storage.attribute(key, at: beside, longestEffectiveRange: &range,
                                    in: NSRange(location: 0, length: storage.length)) != nil else {
                continue
            }
            if isShown == isWithMark {
                storage.removeAttribute(.markdownHidden, range: range)
            } else {
                storage.addAttribute(.markdownHidden, value: true, range: range)
            }
        }
    }

    /// Keeps the cursor's line where it is on screen while something above it changes.
    private func keepingLine(_ change: () -> Void) {
        guard let pane = preview?.markdown else {
            change()
            return
        }
        func line() -> CGFloat {
            let place = min(view.selectedRange().location, max(text.length - 1, 0))
            return pane.frame(of: NSRange(location: place, length: 1)).minY
        }
        let before = line(), top = pane.top
        let isSeen = before >= top && before <= top + pane.scrollView.contentView.bounds.height
        change()
        let moved = line() - before
        // Whatever isn't on screen can move as it likes.
        if isSeen, pane.top == top, moved != 0 {
            pane.scroll(to: top + moved)
        }
    }
}
#endif
