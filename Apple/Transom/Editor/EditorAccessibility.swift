#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// What VoiceOver reads. It asks for text by range and by line, so a long file is never handed over whole.
extension EditorCanvas {
    private static let longestValue = 200_000

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    override func accessibilityLabel() -> String? { file.path.lastPathComponent }
    override func isAccessibilityEnabled() -> Bool { true }

    override func accessibilityValue() -> Any? {
        document.string(in: NSRange(location: 0, length: min(accessibilityNumberOfCharacters(), Self.longestValue)))
    }

    override func accessibilityNumberOfCharacters() -> Int { Int(document.utf16Count()) }
    override func accessibilitySelectedTextRange() -> NSRange { selectedRange() }
    override func accessibilitySelectedText() -> String? {
        var selected = selectedRange()
        selected.length = min(selected.length, Self.longestValue)
        return document.string(in: selected)
    }

    override func setAccessibilitySelectedTextRange(_ range: NSRange) {
        let bytes = document.byteRange(range)
        select { $0.setSelection(bytes.start, bytes.end) }
        didMoveSelection()
    }

    override func setAccessibilitySelectedText(_ text: String?) {
        edit { $0.insertText(std.string(text ?? "")) }
    }

    override func accessibilitySelectedTextRanges() -> [NSValue]? {
        (0..<textView.selectionCount()).map { index in
            let selection = textView.selection(index)
            return NSValue(
                range: document.nsRange(min(selection.anchor, selection.head), max(selection.anchor, selection.head)))
        }
    }

    override func accessibilityVisibleCharacterRange() -> NSRange {
        guard let first = surface.placed.first, let last = surface.placed.last else { return NSRange() }
        return document.nsRange(first.info.start, last.info.end)
    }

    override func accessibilityString(for range: NSRange) -> String? { document.string(in: document.clamped(range)) }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        NSAttributedString(string: document.string(in: document.clamped(range)))
    }

    override func accessibilityInsertionPointLineNumber() -> Int {
        Int(document.lineOf(textView.primarySelection().head).value)
    }

    override func accessibilityLine(for index: Int) -> Int {
        Int(document.lineOf(document.byte(transom.Utf16Offset(value: Int64(index)))).value)
    }

    override func accessibilityRange(forLine line: Int) -> NSRange {
        let line = transom.LineIndex(value: Int64(line))
        let end = line.value + 1 < document.lines() ? document.startOf(line + 1) : document.endOf(line)
        return document.nsRange(document.startOf(line), end)
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect {
        firstRect(forCharacterRange: range, actualRange: nil)
    }

    override func accessibilityRange(for point: NSPoint) -> NSRange {
        NSRange(location: characterIndex(for: point), length: 1)
    }
}
#endif
