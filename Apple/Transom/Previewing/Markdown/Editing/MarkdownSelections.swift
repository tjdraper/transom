#if os(macOS)
import Foundation
import TransomCore

/// What's selected in the file, and where that is on screen.
extension MarkdownEditing {
    /// Everything that's selected in the file, in order. Without anything else, it's a cursor.
    var spans: [transom.SelectionSpan] {
        let textView = canvas.textView
        return (0 ..< textView.selectionCount()).map { textView.selection($0) }
    }

    /// Both ends of all of them.
    var ends: [Int] {
        spans.flatMap { [Int($0.anchor.value), Int($0.head.value)] }
    }

    var hasSeveral: Bool {
        canvas.textView.selectionCount() > 1
    }

    /// Where some of the file is on screen.
    func place(of span: transom.SelectionSpan) -> NSRange {
        guard let parts = preview?.parts else {
            return NSRange()
        }
        let edges = [Int(span.anchor.value), Int(span.head.value)].sorted()
        let places = edges.map { parts.place(ofSource: $0, in: text) }.sorted()
        return NSRange(location: places[0], length: places[1] - places[0])
    }

    /// Where some of the text on screen is from.
    func source(of range: NSRange) -> Range<Int>? {
        guard let parts = preview?.parts, let start = parts.source(at: range.location, in: text),
              let end = parts.source(at: NSMaxRange(range), in: text) else {
            return nil
        }
        return start ..< max(start, end)
    }
}
#endif
