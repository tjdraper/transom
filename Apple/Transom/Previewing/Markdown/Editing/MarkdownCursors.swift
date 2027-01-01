#if os(macOS)
import AppKit
import TransomCore

/// Several cursors. AppKit has one, which is the main one here, so the others are moved by making each the main one for
/// a moment.
extension MarkdownEditing {
    /// What each selection is in, in order.
    var places: transom.PreviewPlaces {
        var places = transom.PreviewPlaces()
        spans.forEach { places.push_back(view.place(at: place(of: $0).location)) }
        return places
    }

    private func isMain(_ span: transom.SelectionSpan) -> Bool {
        let main = canvas.textView.primarySelection()
        return span.anchor == main.anchor && span.head == main.head
    }

    private func show(_ spans: [transom.SelectionSpan]) {
        select(spans)
        showSelection()
        preview?.cursorMoved()
        view.scrollRangeToVisible(view.selectedRange())
    }

    func keepOnlyMain() {
        show([canvas.textView.primarySelection()])
    }

    // MARK: Moving

    /// Moves every cursor, or goes on selecting from it. With `isOnlyCursors`, what has something selected stays.
    func moveEach(by selector: Selector, isOnlyCursors: Bool = false) {
        settle()
        let spans = spans, main = spans.firstIndex(where: isMain) ?? 0
        var moved = spans.map { span in
            isOnlyCursors && span.anchor != span.head ? span : self.moved(span, by: selector)
        }
        moved.append(moved.remove(at: main))
        show(moved)
    }

    private func moved(_ span: transom.SelectionSpan, by selector: Selector) -> transom.SelectionSpan {
        let name = NSStringFromSelector(selector)
        let isExtending = name.hasSuffix("AndModifySelection:")
        let motion = isExtending ? Selector(name.replacingOccurrences(of: "AndModifySelection", with: "")) : selector
        guard let parts = preview?.parts else {
            return span
        }
        let head = parts.place(ofSource: Int(span.head.value), in: text)
        let from = isExtending ? NSRange(location: head, length: 0) : place(of: span)
        let reached = placeAfter(motion, from: from)
        // From an end of what was selected, it has only gone to that end.
        let next = from.length > 0 ? reached : parts.arrowPlace(
            near: reached, from: from.location, isForward: reached >= from.location, in: text
        ) ?? reached
        guard let source = parts.source(at: next, in: text) else {
            return span
        }
        let offset = transom.ByteOffset(value: Int64(source))
        return transom.SelectionSpan(anchor: isExtending ? span.anchor : offset, head: offset)
    }

    /// Where AppKit takes a cursor.
    private func placeAfter(_ motion: Selector, from range: NSRange) -> Int {
        isShowingWhile {
            let clip = view.enclosingScrollView?.contentView
            let origin = clip?.bounds.origin
            view.setSelectedRange(range)
            view.doAppKits(motion)
            if let clip, let origin, clip.bounds.origin != origin {
                clip.scroll(to: origin)
                view.enclosingScrollView?.reflectScrolledClipView(clip)
            }
            return view.selectedRange().location
        }
    }

    // MARK: Adding

    /// Adds a cursor one line on screen above the first, or below the last. Going back the way it came takes away the
    /// last one that was added instead.
    func addCursorOnNextLine(isAbove: Bool) {
        settle()
        let spans = spans
        if let last = rowCursors.last, last.after.elementsEqual(spans, by: Self.isSame) {
            if last.isAbove != isAbove {
                rowCursors.removeLast()
                show(last.before)
                return
            }
        } else {
            rowCursors = []
        }
        guard let edge = isAbove ? spans.first : spans.last, let parts = preview?.parts else {
            return
        }
        let head = parts.place(ofSource: Int(edge.head.value), in: text)
        let motion = isAbove ? #selector(NSResponder.moveUp(_:)) : #selector(NSResponder.moveDown(_:))
        let next = placeAfter(motion, from: NSRange(location: head, length: 0))
        let place = parts.cursorPlace(near: next, isForward: !isAbove) ?? next
        guard isAbove ? place < head : place > head, let source = parts.source(at: place, in: text) else {
            showSelection()
            NSSound.beep()
            return
        }
        let offset = transom.ByteOffset(value: Int64(source))
        show(spans + [transom.SelectionSpan(anchor: offset, head: offset)])
        rowCursors.append(RowCursors(before: spans, after: self.spans, isAbove: isAbove))
    }

    private static func isSame(_ left: transom.SelectionSpan, _ right: transom.SelectionSpan) -> Bool {
        left.anchor == right.anchor && left.head == right.head
    }

    /// Puts one at the end of each paragraph, item, or cell that's selected, or of each line of code.
    func addCursorsToLineEnds() {
        settle()
        guard let parts = preview?.parts else {
            return
        }
        var found: [transom.SelectionSpan] = []
        for range in spans.map(place) {
            var place = range.location
            repeat {
                let line = text.paragraphRange(for: NSRange(location: place, length: 0))
                let end = max(NSMaxRange(line) - 1, line.location)
                if let here = parts.cursorPlace(near: end, isForward: false), here >= line.location,
                   let source = parts.source(at: here, in: text) {
                    let offset = transom.ByteOffset(value: Int64(source))
                    found.append(transom.SelectionSpan(anchor: offset, head: offset))
                }
                place = max(NSMaxRange(line), place + 1)
            } while place < NSMaxRange(range)
        }
        show(found.isEmpty ? spans : found)
    }

    /// Adds a cursor where the mouse is, or a selection as far as it's dragged.
    func addSelection(from event: NSEvent) {
        settle()
        let before = spans
        func place(of event: NSEvent) -> Int {
            view.characterIndexForInsertion(at: view.convert(event.locationInWindow, from: nil))
        }
        let start = place(of: event)
        func add(to end: Int) {
            guard let parts = preview?.parts else {
                return
            }
            let first = start == end ? parts.cursorPlace(near: start, isForward: true) ?? start : min(start, end)
            guard let source = source(of: NSRange(location: first, length: abs(end - start))) else {
                return
            }
            let edge = (start: transom.ByteOffset(value: Int64(source.lowerBound)),
                        end: transom.ByteOffset(value: Int64(source.upperBound)))
            let isBackward = end < start
            select(before + [transom.SelectionSpan(
                anchor: isBackward ? edge.end : edge.start, head: isBackward ? edge.start : edge.end
            )])
            showSelection(withMarks: false)
        }
        add(to: start)
        while let next = view.window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]),
              next.type == .leftMouseDragged {
            view.autoscroll(with: next)
            add(to: place(of: next))
        }
        showSelection()
        preview?.cursorMoved()
    }
}

/// Draws the cursors and selections besides the one that AppKit draws.
final class MarkdownOtherSelections {
    private unowned let view: NSTextView
    private var ranges: [NSRange] = []
    private var carets: [NSTextInsertionIndicator] = []
    private var color = NSColor.selectedTextBackgroundColor

    init(in view: NSTextView) {
        self.view = view
    }

    /// Whether the keyboard is here. Without it, no cursor blinks.
    var isInUse = false {
        didSet { carets.forEach { $0.displayMode = isInUse ? .automatic : .hidden } }
    }

    func show(in look: MarkdownLook) {
        color = look.selection
        carets.forEach { $0.color = look.cursor }
    }

    func show(_ ranges: [NSRange]) {
        guard !ranges.isEmpty || !self.ranges.isEmpty else {
            return
        }
        if ranges.contains(where: { $0.length > 0 }) || self.ranges.contains(where: { $0.length > 0 }) {
            view.needsDisplay = true
        }
        self.ranges = ranges
        let places = ranges.filter { $0.length == 0 }.map(\.location)
        while carets.count > places.count {
            carets.removeLast().removeFromSuperview()
        }
        while carets.count < places.count {
            let caret = NSTextInsertionIndicator()
            caret.color = view.insertionPointColor
            caret.displayMode = isInUse ? .automatic : .hidden
            view.addSubview(caret)
            carets.append(caret)
        }
        for (caret, place) in zip(carets, places) {
            caret.frame = frame(at: place)
        }
    }

    /// Call after the text is laid out again, which can have moved them.
    func refresh() {
        show(ranges.filter { NSMaxRange($0) <= view.textStorage?.length ?? 0 })
    }

    private func frame(at place: Int) -> NSRect {
        guard let manager = view.layoutManager, let length = view.textStorage?.length, length > 0 else {
            return .zero
        }
        let glyph = manager.glyphIndexForCharacter(at: min(place, length - 1))
        let line = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let left = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX
        let inside = manager.location(forGlyphAt: glyph).x
        let origin = view.textContainerOrigin
        return NSRect(x: left + inside + origin.x - 1, y: line.minY + origin.y, width: 2, height: line.height)
    }

    func draw(in rect: NSRect) {
        guard let manager = view.layoutManager, let container = view.textContainer else {
            return
        }
        let origin = view.textContainerOrigin
        color.setFill()
        for range in ranges where range.length > 0 {
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            manager.enumerateEnclosingRects(
                forGlyphRange: glyphs, withinSelectedGlyphRange: glyphs, in: container
            ) { selected, _ in
                let selected = selected.offsetBy(dx: origin.x, dy: origin.y)
                if selected.intersects(rect) {
                    selected.fill()
                }
            }
        }
    }
}
#endif
