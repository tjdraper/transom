#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Input methods, the accent popover, dictation, and the emoji picker all type through this.
extension EditorCanvas: @preconcurrency NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = std.string(plainText(string))
        edit { textView in
            if replacementRange.location == NSNotFound || textView.hasMarkedText() {
                // One character at a time is someone typing. More is dictation, or an input method.
                if text.size() == 1, !textView.hasMarkedText() {
                    textView.typeText(text)
                    textView.curlQuotes(typed: text)
                } else {
                    textView.insertText(text)
                }
            } else {
                textView.replaceTyped(document.byteRange(replacementRange), text)
            }
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        edit { textView in
            if replacementRange.location != NSNotFound, !textView.hasMarkedText() {
                let range = document.byteRange(replacementRange)
                textView.setSelection(range.start, range.end)
            }
            textView.setMarkedText(
                std.string(plainText(string)), Int64(selectedRange.location), Int64(NSMaxRange(selectedRange))
            )
        }
    }

    func unmarkText() {
        edit { $0.commitMarkedText() }
    }

    func selectedRange() -> NSRange {
        let selection = textView.primarySelection()
        return document.nsRange(min(selection.anchor, selection.head), max(selection.anchor, selection.head))
    }

    func markedRange() -> NSRange {
        guard textView.hasMarkedText() else { return NSRange(location: NSNotFound, length: 0) }
        let range = textView.markedRange()
        return document.nsRange(range.start, range.end)
    }

    func hasMarkedText() -> Bool { textView.hasMarkedText() }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        let clamped = document.clamped(range)
        actualRange?.pointee = clamped
        return NSAttributedString(string: document.string(in: clamped), attributes: [.font: surface.font.font])
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        actualRange?.pointee = range
        let bytes = document.byteRange(range)
        let rect = surface.rects(from: bytes.start, to: bytes.end).first ?? surface.caretRect(at: bytes.start) ?? .zero
        return window?.convertToScreen(convert(rect, to: nil)) ?? rect
    }

    func characterIndex(for point: NSPoint) -> Int {
        guard let window else { return NSNotFound }
        let local = convert(window.convertPoint(fromScreen: point), from: nil)
        return Int(document.utf16(surface.offset(at: local)).value)
    }

    private func plainText(_ value: Any) -> String {
        (value as? NSAttributedString)?.string ?? value as? String ?? ""
    }
}

extension EditorCanvas: NSTextInputTraits {}
#endif
