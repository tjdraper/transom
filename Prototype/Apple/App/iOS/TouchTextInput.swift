#if os(iOS)
import CxxStdlib
import TransomCore
import UIKit

/// A place in the text. UIKit counts in UTF-16, so this does too.
final class TextPosition: UITextPosition {
    let offset: Int

    init(_ offset: Int) {
        self.offset = offset
    }
}

final class TextRange: UITextRange {
    let range: NSRange

    init(_ range: NSRange) {
        self.range = range
    }

    override var start: UITextPosition { TextPosition(range.location) }
    override var end: UITextPosition { TextPosition(NSMaxRange(range)) }
    override var isEmpty: Bool { range.length == 0 }
}

private final class SelectionRect: UITextSelectionRect {
    private let area: CGRect
    private let isFirst: Bool
    private let isLast: Bool

    init(area: CGRect, isFirst: Bool, isLast: Bool) {
        self.area = area
        self.isFirst = isFirst
        self.isLast = isLast
    }

    override var rect: CGRect { area }
    override var writingDirection: NSWritingDirection { .leftToRight }
    override var containsStart: Bool { isFirst }
    override var containsEnd: Bool { isLast }
    override var isVertical: Bool { false }
}

extension TouchTextCanvas: UITextInput {
    private func nsRange(_ range: UITextRange) -> NSRange { (range as? TextRange)?.range ?? NSRange() }
    private func offset(_ position: UITextPosition) -> Int { (position as? TextPosition)?.offset ?? 0 }
    private func byte(_ position: UITextPosition) -> transom.ByteOffset {
        document.byte(transom.Utf16Offset(value: Int64(offset(position))))
    }

    // MARK: Text

    var hasText: Bool { document.utf16Count() > 0 }

    func insertText(_ text: String) {
        if text == "\n" {
            document.insertNewline()
        } else {
            document.insertText(std.string(text))
        }
        didEdit()
    }

    func deleteBackward() {
        document.removeInDirection(.Left)
        didEdit()
    }

    func text(in range: UITextRange) -> String? { document.string(in: document.clamped(nsRange(range))) }

    func replace(_ range: UITextRange, withText text: String) {
        document.replace(document.byteRange(nsRange(range)), std.string(text))
        didEdit()
    }

    // MARK: Selection and marked text

    var selectedTextRange: UITextRange? {
        get {
            let selection = document.primarySelection()
            return TextRange(document.nsRange(min(selection.anchor, selection.head), max(selection.anchor, selection.head)))
        }
        set {
            guard let newValue else { return }
            let range = document.byteRange(nsRange(newValue))
            document.setSelection(range.start, range.end)
            editor?.refresh()
        }
    }

    var markedTextRange: UITextRange? {
        guard document.hasMarkedText() else { return nil }
        let range = document.markedRange()
        return TextRange(document.nsRange(range.start, range.end))
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        document.setMarkedText(
            std.string(markedText ?? ""), Int64(selectedRange.location), Int64(NSMaxRange(selectedRange)))
        didEdit()
    }

    func unmarkText() {
        document.commitMarkedText()
        didEdit()
    }

    // MARK: Positions

    var beginningOfDocument: UITextPosition { TextPosition(0) }
    var endOfDocument: UITextPosition { TextPosition(Int(document.utf16Count())) }

    func textRange(from: UITextPosition, to: UITextPosition) -> UITextRange? {
        let start = min(offset(from), offset(to))
        return TextRange(NSRange(location: start, length: max(offset(from), offset(to)) - start))
    }

    func position(from position: UITextPosition, offset distance: Int) -> UITextPosition? {
        let target = offset(position) + distance
        return target >= 0 && target <= Int(document.utf16Count()) ? TextPosition(target) : nil
    }

    func position(
        from position: UITextPosition, in direction: UITextLayoutDirection, offset distance: Int
    ) -> UITextPosition? {
        switch direction {
        case .left: return self.position(from: position, offset: -distance)
        case .right: return self.position(from: position, offset: distance)
        case .up, .down:
            let from = document.position(byte(position))
            let row = from.row + Int64(direction == .up ? -distance : distance)
            guard row >= 0, row < document.rowCount() else { return nil }
            return TextPosition(Int(document.utf16(document.offsetAt(row, from.x)).value))
        @unknown default: return nil
        }
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
        let (left, right) = (offset(position), offset(other))
        return left < right ? .orderedAscending : (left > right ? .orderedDescending : .orderedSame)
    }

    func offset(from: UITextPosition, to: UITextPosition) -> Int { offset(to) - offset(from) }

    func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection) -> UITextPosition? {
        direction == .left || direction == .up ? range.start : range.end
    }

    func characterRange(
        byExtending position: UITextPosition, in direction: UITextLayoutDirection
    ) -> UITextRange? {
        direction == .left || direction == .up
            ? textRange(from: beginningOfDocument, to: position) : textRange(from: position, to: endOfDocument)
    }

    func baseWritingDirection(
        for position: UITextPosition, in direction: UITextStorageDirection
    ) -> NSWritingDirection { .leftToRight }

    func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {}

    // MARK: Geometry

    func firstRect(for range: UITextRange) -> CGRect {
        let bytes = document.byteRange(nsRange(range))
        return surface.rects(from: bytes.start, to: bytes.end).first ?? caretRect(for: range.start)
    }

    func caretRect(for position: UITextPosition) -> CGRect {
        let target = byte(position)
        if let rect = surface.caretRect(at: target) {
            return rect
        }
        // Scrolled out of sight, but UIKit still needs to know which way.
        let place = document.position(target)
        let rowHeight = surface.font.rowHeight
        return CGRect(
            x: surface.textLeft + place.x - surface.scrollX, y: (Double(place.row) - surface.topRow) * rowHeight,
            width: 2, height: rowHeight)
    }

    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
        let bytes = document.byteRange(nsRange(range))
        let rects = surface.rects(from: bytes.start, to: bytes.end)
        let startsHere = surface.placed.first.map { $0.info.start <= bytes.start } ?? false
        let endsHere = surface.placed.last.map { bytes.end <= $0.info.end } ?? false
        return rects.enumerated().map { index, rect in
            SelectionRect(
                area: rect, isFirst: index == 0 && startsHere, isLast: index == rects.count - 1 && endsHere)
        }
    }

    func closestPosition(to point: CGPoint) -> UITextPosition? {
        TextPosition(Int(document.utf16(surface.offset(at: point)).value))
    }

    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? {
        let closest = Int(document.utf16(surface.offset(at: point)).value)
        let limits = nsRange(range)
        return TextPosition(min(max(closest, limits.location), NSMaxRange(limits)))
    }

    func characterRange(at point: CGPoint) -> UITextRange? {
        let start = Int(document.utf16(surface.offset(at: point)).value)
        return TextRange(document.clamped(NSRange(location: start, length: 1)))
    }
}
#endif
