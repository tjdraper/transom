#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Has what's done in a preview change the file's own text, with the cursor and undo that its code has. The preview
/// never changes any text by itself, and only shows what came of it.
final class MarkdownEditing {
    struct RowCursors {
        let before: [transom.SelectionSpan]
        let after: [transom.SelectionSpan]
        let isAbove: Bool
    }

    /// Reading a file this long takes a small part of a frame, so there's no need to do it on another thread.
    private static let quickToRead: Int64 = 40000

    weak var preview: MarkdownFilePreview?
    let canvas: EditorCanvas
    unowned let view: MarkdownEditingView
    /// While the text is being changed here, and what's on screen follows at the end.
    private(set) var isChanging = false
    /// Whether anything was typed here since it was opened.
    private(set) var hasTyped = false
    /// While the selection on screen is made to follow the file's, and not the other way.
    private(set) var isShowing = false
    // Where the cursor was last, which says which way it's going.
    private var lastPlace = 0
    // The parts with marks that show.
    var withMarks: Set<UUID> = []
    // What adding a cursor above or below did, so that going back the way it came takes it away again.
    var rowCursors: [RowCursors] = []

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

    /// The other end of what's selected, or the cursor.
    var anchor: Int {
        Int(canvas.textView.primarySelection().anchor.value)
    }

    var text: NSString {
        view.string as NSString
    }

    // MARK: Changing the text

    /// Changes the file's text. `isUrgent` is for what the system asks about right after, and `isStayingPut` leaves the
    /// cursor wherever it is, on screen or not.
    func change(isUrgent: Bool = false, isStayingPut: Bool = false, _ change: (transom.DocumentView) -> Void) {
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
        hasTyped = hasTyped || !changes.isEmpty
        // Past this many, reading the file again is quicker.
        let canTake = wasCurrent && !isUrgent && !changes.isEmpty && changes.count <= 50
        let isTaken = canTake && isShowingWhile {
            changes.allSatisfy { change in
                let range = Int(change.range.start.value) ..< Int(change.range.end.value)
                return preview.take(range, with: String(change.text))
            }
        }
        if isTaken {
            preview.tookChanges()
            showSelection(withMarks: false)
            preview.update()
            preview.findAgain()
        } else {
            follow(isUrgent: isUrgent)
        }
        if !isStayingPut {
            view.scrollRangeToVisible(view.selectedRange())
        }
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
            preview?.cursorMoved()
            preview?.update()
        }
        showSelection()
        preview?.findAgain()
    }

    func isShowingWhile<Result>(_ change: () -> Result) -> Result {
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
        // What's selected stays where it is while it's being selected.
        if withMarks || anchor == cursor {
            showWritten()
        }
        moveOntoScreen()
        let range = place(of: canvas.textView.primarySelection())
        lastPlace = range.location
        if range != view.selectedRange() {
            isShowingWhile { view.setSelectedRange(range) }
        }
        showOthers()
        if withMarks {
            showMarks()
        }
    }

    /// Shows every selection but the main one, which is AppKit's own.
    private func showOthers() {
        let main = canvas.textView.primarySelection()
        let others = hasSeveral ? spans.filter { $0.anchor != main.anchor || $0.head != main.head } : []
        view.others.show(others.map(place))
    }

    /// Moves the file's cursor to where it's seen, when it's in something that isn't on screen, such as the brackets of
    /// a task that has just become a box. What's typed next would go there too.
    private func moveOntoScreen() {
        guard !hasSeveral, let parts = preview?.parts, preview?.isEmptyPlaceShown == true,
              !canvas.textView.hasMarkedText(),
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
        let ranges = view.selectedRanges.map(\.rangeValue)
        guard ranges.count < 2 else {
            select(ranges.compactMap(source), isMain: nil)
            showSelection()
            preview.cursorMoved()
            return
        }
        var range = view.selectedRange()
        if range.length == 0 {
            let isClick = NSApp.currentEvent.map { [.leftMouseDown, .leftMouseUp].contains($0.type) } == true
            let isForward = isClick || range.location >= lastPlace
            let place = isClick ? preview.parts.cursorPlace(near: range.location, isForward: isForward)
                : preview.parts.arrowPlace(near: range.location, from: lastPlace, isForward: isForward, in: text)
            range.location = place ?? range.location
        }
        guard let source = source(of: range) else {
            return
        }
        select(source)
        lastPlace = range.location
        let isWritten = preview.isInWritten(source)
        if range.length == 0 || isWritten || place(of: canvas.textView.primarySelection()) != range {
            showSelection(withMarks: isWritten)
        }
        showOthers()
        showMarks()
        preview.cursorMoved()
    }

    func select(_ range: Range<Int>) {
        select([range], isMain: nil)
    }

    /// Selects several parts of the file at once. The last is the main one, unless it's another that's said to be.
    func select(_ ranges: [Range<Int>], isMain: Int?) {
        var spans = ranges.map { range in
            transom.SelectionSpan(
                anchor: .init(value: Int64(range.lowerBound)), head: .init(value: Int64(range.upperBound))
            )
        }
        if let isMain {
            spans.append(spans.remove(at: isMain))
        }
        select(spans)
    }

    func select(_ spans: [transom.SelectionSpan]) {
        guard !spans.isEmpty else {
            return
        }
        select(with: { textView in
            var all = transom.SelectionSpans()
            spans.forEach { all.push_back($0) }
            textView.selectSpans(all)
        })
    }

    func select(with change: (transom.DocumentView) -> Void) {
        isChanging = true
        canvas.select(change)
        isChanging = false
        preview?.onZoom?()
    }

    func selectAll() {
        select(0 ..< Int(canvas.document.byteCount()))
        settle()
        showSelection()
    }

    /// Goes to the first or the last place in the file, which can be a fence that isn't on screen yet.
    func goToEnd(isStart: Bool) {
        settle()
        guard let parts = preview?.parts else {
            return
        }
        let place = isStart ? 0 : parts.sourceEnd
        select(place ..< place)
        showSelection()
        preview?.cursorMoved()
        view.scrollRangeToVisible(view.selectedRange())
    }
}
#endif
