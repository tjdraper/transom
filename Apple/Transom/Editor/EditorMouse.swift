#if os(macOS)
import AppKit
import TransomCore

/// What the mouse is selecting, from when its button goes down until it comes up.
final class MouseSelection {
    enum Unit {
        case character, word, line
        /// A rectangle, from a corner that can be past the end of its line.
        case columns(from: transom.RowPosition)
        /// One more selection, beside the ones there were.
        case another([transom.SelectionSpan])
    }

    var unit = Unit.character
    var start = transom.ByteOffset()
    /// Whether the button went down on one of the gutter's marks or a placeholder, which selects nothing.
    var isOnMark = false
    /// Goes on scrolling while the pointer is held still outside the text, which sends no events.
    var scrolling: CADisplayLink?

    func stopScrolling() {
        scrolling?.invalidate()
        scrolling = nil
    }
}

extension EditorCanvas {
    override func scrollWheel(with event: NSEvent) { editor?.scrollView.scrollWheel(with: event) }

    override func resetCursorRects() {
        addCursorRect(
            CGRect(x: surface.gutterWidth, y: 0, width: bounds.width - surface.gutterWidth, height: bounds.height),
            cursor: .iBeam)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if inputContext?.handleEvent(event) == true { return }
        let point = convert(event.locationInWindow, from: nil)
        file.commitComposing()
        if foldLine(for: event, at: point) || showOldLines(at: point) {
            selecting.isOnMark = true
            return
        }
        selecting.isOnMark = false
        let offset = surface.offset(at: point)
        selecting.start = offset
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if modifiers == [.option, .shift] {
            selecting.unit = .another((0..<textView.selectionCount()).map(textView.selection))
            textView.addCursor(offset)
        } else if modifiers == .shift {
            selecting.unit = .character
            selecting.start = textView.primarySelection().anchor
            textView.setSelection(selecting.start, offset)
        } else if event.clickCount == 1, modifiers == .option || textView.selectsColumns() {
            selecting.unit = .columns(from: surface.rowPosition(at: point))
            textView.setSelection(offset, offset)
        } else {
            select(clicks: event.clickCount, at: offset)
        }
        didSelect()
    }

    private func select(clicks: Int, at offset: transom.ByteOffset) {
        switch clicks {
        case 1:
            selecting.unit = .character
            textView.setSelection(offset, offset)
        case 2:
            selecting.unit = .word
            textView.selectWord(offset)
        default:
            selecting.unit = .line
            textView.selectLine(offset)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !selecting.isOnMark else {
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        extendSelection(to: point)
        if distanceOutside(point) == .zero {
            selecting.stopScrolling()
        } else if selecting.scrolling == nil {
            let scrolling = displayLink(target: self, selector: #selector(scrollWhileDragging(_:)))
            scrolling.add(to: .main, forMode: .common)
            selecting.scrolling = scrolling
        }
    }

    override func mouseUp(with _: NSEvent) {
        selecting.stopScrolling()
    }

    @objc private func scrollWhileDragging(_ scrolling: CADisplayLink) {
        guard let window, NSEvent.pressedMouseButtons & 1 != 0 else {
            selecting.stopScrolling()
            return
        }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        // Faster the further out it is, and the same on every display.
        let speed = (scrolling.targetTimestamp - scrolling.timestamp) * 12
        let distance = distanceOutside(point)
        editor?.scroll(by: CGSize(width: distance.width * speed, height: distance.height * speed))
        extendSelection(to: point)
    }

    private func distanceOutside(_ point: CGPoint) -> CGSize {
        func past(_ value: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
            value < range.lowerBound ? value - range.lowerBound : max(value - range.upperBound, 0)
        }
        let left = min(surface.gutterWidth, bounds.maxX)
        return CGSize(width: past(point.x, left...bounds.maxX), height: past(point.y, 0...bounds.maxY))
    }

    private func extendSelection(to point: CGPoint) {
        let offset = surface.offset(at: point)
        switch selecting.unit {
        case .character: textView.setSelection(selecting.start, offset)
        case .word, .line: extendByUnits(to: offset)
        case let .columns(from): textView.selectColumns(from, surface.rowPosition(at: point))
        case let .another(others):
            var spans = transom.SelectionSpans()
            for span in others {
                spans.push_back(span)
            }
            spans.push_back(transom.SelectionSpan(anchor: selecting.start, head: offset))
            textView.selectSpans(spans)
        }
        didSelect()
    }

    private func extendByUnits(to offset: transom.ByteOffset) {
        var isWord = false
        if case .word = selecting.unit {
            isWord = true
        }
        func unit(at offset: transom.ByteOffset) -> (transom.ByteOffset, transom.ByteOffset) {
            if isWord {
                textView.selectWord(offset)
            } else {
                textView.selectLine(offset)
            }
            let selection = textView.primarySelection()
            return (selection.anchor, selection.head)
        }
        let start = unit(at: selecting.start)
        let end = unit(at: offset)
        if offset < selecting.start {
            textView.setSelection(start.1, end.0)
        } else {
            textView.setSelection(start.0, end.1)
        }
    }

    /// Without going to the cursor. It's under the pointer already, and a click near an edge would move the
    /// text away from it.
    private func didSelect() {
        editor?.refresh()
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }
}
#endif
