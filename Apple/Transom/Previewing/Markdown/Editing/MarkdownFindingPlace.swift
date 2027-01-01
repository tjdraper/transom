#if os(macOS)
import AppKit
import TransomCore

/// Finds in the text of a Markdown file from its preview, and so also what doesn't show there. Going to something
/// shows it, as putting the cursor there does.
final class MarkdownFindingPlace: FindingPlace {
    // Marking more slows down typing, and nobody goes through them all.
    private static let mostMarked: Int64 = 5000

    private unowned let editing: MarkdownEditing
    private unowned let pane: MarkdownPane
    private var isMarked = false
    private weak var bar: FindBar?

    init(_ editing: MarkdownEditing, in pane: MarkdownPane) {
        self.editing = editing
        self.pane = pane
    }

    var canvas: EditorCanvas {
        editing.canvas
    }

    var showsMatches = false {
        didSet { mark() }
    }

    func add(_ bar: FindBar) {
        self.bar = bar
        pane.addSubview(bar)
    }

    func barChanged() {
        pane.findBar = bar?.superview == pane ? bar : nil
        pane.needsLayout = true
        if pane.findBar != nil {
            pane.layoutSubtreeIfNeeded()
        }
    }

    func focusText() {
        pane.window?.makeFirstResponder(editing.view)
    }

    func becomeActive() {
        editing.preview?.onFocus?()
    }

    func changeSelection(_ change: (transom.DocumentView) -> Void) {
        editing.settle()
        editing.select(with: change)
    }

    func changeText(isStayingPut: Bool, _ change: (transom.DocumentView) -> Void) {
        editing.change(isStayingPut: isStayingPut, change)
    }

    func refreshMatches(isGoing: Bool) {
        if isGoing {
            editing.showSelection()
            let range = editing.view.selectedRange()
            pane.reveal(range.length > 0 ? range : NSRange(location: min(range.location, lastPlace), length: 1))
            if range.length > 0 {
                editing.view.showFindIndicator(for: range)
            }
        }
        editing.preview?.findAgain()
    }

    private var lastPlace: Int {
        max(editing.text.length - 1, 0)
    }

    /// Marks what was found where it shows. What's in a mark that's hidden has no width until someone goes to it.
    func mark() {
        guard let manager = editing.view.layoutManager, let preview = editing.preview, preview.isCurrent,
              isMarked || showsMatches else {
            return
        }
        let all = NSRange(location: 0, length: editing.text.length)
        manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
        isMarked = showsMatches
        guard showsMatches else {
            return
        }
        let textView = canvas.textView, color = pane.finding.color
        for index in 0 ..< min(textView.matchCount(), Self.mostMarked) {
            let match = textView.match(index)
            let range = editing.place(of: .init(anchor: match.start, head: match.end))
            if range.length > 0 {
                manager.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
            }
        }
    }
}
#endif
