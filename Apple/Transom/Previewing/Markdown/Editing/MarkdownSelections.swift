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
        // All of it, with the footnotes that are shown after the end.
        let edges = [Int(span.anchor.value), Int(span.head.value)].sorted()
        if edges[0] == 0, edges[1] > 0, edges[1] == Int(canvas.document.byteCount()) {
            return NSRange(location: 0, length: text.length)
        }
        let places = edges.map { parts.place(ofSource: $0, in: text) }.sorted()
        return NSRange(location: places[0], length: places[1] - places[0])
    }

    /// Where some of the text on screen is from. A footnote is written somewhere else than what's above it on screen,
    /// so a selection ends at the edge of one.
    func source(of range: NSRange) -> Range<Int>? {
        guard let parts = preview?.parts, let first = parts.part(at: range.location),
              let start = parts.source(at: range.location, in: text) else {
            return nil
        }
        let last = parts.part(at: max(NSMaxRange(range) - 1, range.location)) ?? first
        var until = NSMaxRange(range)
        if parts.parts[last].isFootnote, last != first {
            let edge = parts.parts[first].isFootnote ? first : parts.parts.partitionPoint { !$0.isFootnote } - 1
            until = min(until, max(parts.places[edge + 1] - 1, range.location))
        }
        let end = parts.source(at: until, in: text) ?? start
        return start ..< max(start, end)
    }
}
#endif
