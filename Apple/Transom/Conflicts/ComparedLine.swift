#if os(macOS)
import AppKit
import TransomCore

/// One line of one version, ready to be drawn.
struct ComparedLine {
    /// The most of a line that's shown. A minified file's is cut to where the two versions differ.
    private static let mostShown = 2000
    private static let shownBefore = 80

    let number: Int64
    let text: NSAttributedString

    /// `other` is the line beside it in the other version, when it has one that differs.
    init(
        _ line: Int64, in document: transom.Document, besides other: String?, style: ComparisonStyle, mark: CGColor?
    ) {
        let (font, theme) = (style.font, style.theme)
        number = line + 1
        let index = transom.LineIndex(value: line)
        let string = document.lineString(line) as NSString
        let differing = other.map { Self.differing(string, $0 as NSString) }
        let text = NSMutableAttributedString(string: string as String, attributes: [
            .font: font.font as NSFont,
            .foregroundColor: NSColor(cgColor: theme.text) ?? .textColor,
            .paragraphStyle: Self.paragraphs(font),
        ])
        let start = document.startOf(index)
        let first = Int(document.utf16(start).value)
        for span in document.styles(index) {
            let from = transom.ByteOffset(value: start.value + Int64(span.start))
            var range = document.nsRange(from, transom.ByteOffset(value: from.value + Int64(span.length)))
            range.location -= first
            if range.location >= 0, NSMaxRange(range) <= text.length,
               let color = NSColor(cgColor: theme.color(for: span.style)) {
                text.addAttribute(.foregroundColor, value: color, range: range)
            }
        }
        if let differing, differing.length > 0, let mark, let color = NSColor(cgColor: mark) {
            text.addAttribute(.backgroundColor, value: color, range: differing)
        }
        self.text = Self.cut(text, around: differing?.location ?? 0)
    }

    private static func cut(_ text: NSMutableAttributedString, around place: Int) -> NSAttributedString {
        guard text.length > mostShown else {
            return text
        }
        let string = text.string as NSString
        let from = min(max(place - shownBefore, 0), text.length - mostShown)
        let range = string.rangeOfComposedCharacterSequences(for: NSRange(location: from, length: mostShown))
        let shown = NSMutableAttributedString(attributedString: text.attributedSubstring(from: range))
        let attributes = shown.attributes(at: 0, effectiveRange: nil).filter { $0.key != .backgroundColor }
        let dots = NSAttributedString(string: "…", attributes: attributes)
        if range.location > 0 {
            shown.insert(dots, at: 0)
        }
        if NSMaxRange(range) < text.length {
            shown.append(dots)
        }
        return shown
    }

    /// What's between the first character that isn't the other's and the last, in whole characters. Nothing when
    /// hardly any of the line is the same, since marking all of it says no more than its background does.
    static func differing(_ line: NSString, _ other: NSString) -> NSRange {
        let shorter = min(line.length, other.length)
        var start = 0
        while start < shorter, line.character(at: start) == other.character(at: start) {
            start += 1
        }
        var end = 0
        while end < shorter - start,
              line.character(at: line.length - 1 - end) == other.character(at: other.length - 1 - end) {
            end += 1
        }
        let same = line.substring(to: start) + line.substring(from: line.length - end)
        guard same.contains(where: { !$0.isWhitespace }), start + end < line.length else {
            return NSRange(location: min(start, line.length), length: 0)
        }
        return line.rangeOfComposedCharacterSequences(
            for: NSRange(location: start, length: line.length - start - end)
        )
    }

    private static func paragraphs(_ font: EditorFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.tabStops = []
        style.defaultTabInterval = font.cellWidth * CGFloat(font.tabColumns)
        style.minimumLineHeight = font.rowHeight
        style.maximumLineHeight = font.rowHeight
        style.lineBreakMode = .byCharWrapping
        return style
    }
}

extension transom.Document {
    /// A line without its ending.
    func lineString(_ line: Int64) -> String {
        let index = transom.LineIndex(value: line)
        return string(in: nsRange(startOf(index), visibleEnd(index)))
    }

    /// How many lines there are to show, without the empty one that a last newline leaves.
    var shownLineCount: Int64 {
        let last = lines() - 1
        return startOf(transom.LineIndex(value: last)).value == byteCount() ? last : last + 1
    }
}
#endif
