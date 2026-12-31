#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Some lines as they were in the last commit, with their highlighting.
final class OldLines {
    // More than fit on any screen. The rest are plain.
    private static let mostHighlighted: Int64 = 1000

    private let document: transom.Document = transom.Document.create()
    private let lines: transom.LineRange
    private let parsing: BackgroundParsing

    init(_ change: transom.LineChange, in text: transom.Rope, language: transom.Language) {
        lines = change.before
        document.showText(text)
        document.highlight(language)
        parsing = BackgroundParsing(of: document)
    }

    private var start: transom.ByteOffset {
        document.startOf(lines.first)
    }

    /// Without the last line's own ending.
    var string: String {
        guard lines.first.value < lines.end.value else {
            return ""
        }
        let end = document.visibleEnd(transom.LineIndex(value: lines.end.value - 1))
        return document.string(in: document.nsRange(start, end))
    }

    /// Colors the text, and once more if some of it had to be parsed first.
    func highlight(_ text: NSTextStorage, theme: EditorTheme) {
        color(text, theme)
        parsing.startIfNeeded { [weak self, weak text] in
            if let self, let text {
                color(text, theme)
            }
        }
    }

    private func color(_ text: NSTextStorage, _ theme: EditorTheme) {
        text.beginEditing()
        let last = min(lines.end.value, lines.first.value + Self.mostHighlighted)
        for index in lines.first.value ..< max(last, lines.first.value) {
            let line = transom.LineIndex(value: index)
            let lineStart = document.startOf(line)
            for span in document.styles(line) {
                let from = transom.ByteOffset(value: lineStart.value + Int64(span.start))
                let until = transom.ByteOffset(value: from.value + Int64(span.length))
                var range = document.nsRange(from, until)
                range.location -= Int(document.utf16(start).value)
                if NSMaxRange(range) <= text.length, let color = NSColor(cgColor: theme.style(span.style).color) {
                    text.addAttribute(.foregroundColor, value: color, range: range)
                }
            }
        }
        text.endEditing()
    }
}
#endif
