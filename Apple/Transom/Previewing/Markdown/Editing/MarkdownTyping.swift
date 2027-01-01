#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Typing, input methods, the accent popover, and dictation, all of which go to the file.
extension MarkdownEditingView {
    private func plain(_ value: Any) -> String {
        (value as? NSAttributedString)?.string ?? value as? String ?? ""
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard let editing, let canvas else {
            return
        }
        let isComposed = canvas.textView.hasMarkedText()
        if !isComposed {
            editing.settle()
        }
        let place = place, places = editing.places, text = std.string(plain(string))
        let replaced = replacementRange.location == NSNotFound || isComposed ? nil : source(of: replacementRange)
        var isDone = true
        editing.change(isUrgent: isComposed) { textView in
            if let replaced {
                textView.replaceTyped(replaced, text)
            } else {
                // What was composed is typed again, as a whole.
                textView.cancelMarkedText()
                isDone = textView.selectionCount() > 1 ? textView.typeAtEachCursor(text, places)
                    : textView.typeInPreview(text, place)
                textView.curlQuotes(typed: text)
            }
        }
        if !isDone {
            NSSound.beep()
        }
        if isComposed {
            showComposing()
        }
    }

    private func source(of range: NSRange) -> transom.ByteRange? {
        guard let parts = editing?.preview?.parts, let start = parts.source(at: range.location, in: shownText),
              let end = parts.source(at: NSMaxRange(range), in: shownText) else {
            return nil
        }
        return .init(start: .init(value: Int64(start)), end: .init(value: Int64(max(start, end))))
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        guard let editing, let canvas, !isAcrossBlocks else {
            return
        }
        let isComposing = canvas.textView.hasMarkedText()
        if !isComposing {
            editing.settle()
        }
        let replaced = replacementRange.location == NSNotFound || isComposing ? nil : source(of: replacementRange)
        let text = std.string(plain(string))
        editing.change(isUrgent: true) { textView in
            if let replaced {
                textView.setSelection(replaced.start, replaced.end)
            }
            textView.setMarkedText(text, Int64(selectedRange.location), Int64(NSMaxRange(selectedRange)))
        }
        showComposing()
    }

    override func unmarkText() {
        // AppKit asks for it whenever the selection is set, also when that's to show what's being composed.
        guard let editing, !editing.isShowing, !editing.isChanging, hasMarkedText() else {
            return
        }
        editing.change(isUrgent: true) { $0.commitMarkedText() }
        showComposing()
    }

    override func hasMarkedText() -> Bool {
        canvas?.textView.hasMarkedText() == true
    }

    override func markedRange() -> NSRange {
        guard let canvas, let parts = editing?.preview?.parts, hasMarkedText() else {
            return NSRange(location: NSNotFound, length: 0)
        }
        let range = canvas.textView.markedRange()
        let start = parts.place(ofSource: Int(range.start.value), in: shownText)
        return NSRange(
            location: start, length: max(parts.place(ofSource: Int(range.end.value), in: shownText) - start, 0)
        )
    }

    /// Underlines what an input method is composing.
    private func showComposing() {
        let all = NSRange(location: 0, length: shownText.length)
        layoutManager?.removeTemporaryAttribute(.underlineStyle, forCharacterRange: all)
        let marked = markedRange()
        if marked.location != NSNotFound, marked.length > 0 {
            layoutManager?.addTemporaryAttribute(
                .underlineStyle, value: NSUnderlineStyle.single.rawValue, forCharacterRange: marked
            )
        }
        inputContext?.invalidateCharacterCoordinates()
    }
}
#endif
