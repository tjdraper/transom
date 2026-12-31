#if os(macOS)
import CxxStdlib
import TransomCore
import TransomKit

/// Finds where a match is in its file's text, which can have changed since the search.
extension transom.Document {
    /// How far from its line a match is looked for, in lines.
    private static var farthest: Int64 { 5000 }
    private static var longestLine: Int64 { 500 }

    func string(_ start: TransomKit.ByteOffset, _ end: TransomKit.ByteOffset) -> String {
        DocumentText(currentText()).string(from: start, to: end)
    }

    /// The match where its line is now: where it should be, or else the nearest line that says the same. When there's
    /// none, it's the start of the line it was on.
    func finding(_ match: TextMatch) -> TextMatch {
        let size = ByteOffset(endOf: match.text)
        if says(match.text, at: match.lineStart) {
            return match
        }
        let last = lines() - 1
        // Of a long line, only a part is known, and it isn't at the line's start.
        for distance in 0 ... min(Self.farthest, last) {
            for line in Set([match.line - distance, match.line + distance]) where (0 ... last).contains(line) {
                let start = ByteOffset(Int(startOf(transom.LineIndex(value: line)).value))
                let end = ByteOffset(Int(visibleEnd(transom.LineIndex(value: line)).value))
                if end - start == size, says(match.text, at: start) {
                    let shift = start - match.lineStart
                    return TextMatch(
                        start: match.start + shift, end: match.end + shift, line: line, lineStart: start,
                        text: match.text, replacement: match.replacement
                    )
                }
            }
        }
        let line = min(max(match.line, 0), last)
        let start = ByteOffset(Int(startOf(transom.LineIndex(value: line)).value))
        return reading(TextMatch(
            start: start, end: start, line: line, lineStart: start, text: "", replacement: match.replacement
        ))
    }

    /// The match as far from where it was as another one of the file's turned out to be, when its line is there.
    func shifting(_ match: TextMatch, asFrom old: TextMatch, to new: TextMatch) -> TextMatch {
        let shift = new.lineStart - old.lineStart
        guard says(match.text, at: match.lineStart + shift) else {
            return match
        }
        return TextMatch(
            start: match.start + shift, end: match.end + shift, line: match.line + new.line - old.line,
            lineStart: match.lineStart + shift, text: match.text, replacement: match.replacement
        )
    }

    private func says(_ text: String, at start: TransomKit.ByteOffset) -> Bool {
        let end = start + ByteOffset(endOf: text)
        return start >= 0 && end.bytes <= Int(byteCount()) && string(start, end).utf8.elementsEqual(text.utf8)
    }

    /// The match with its line, and the line's text, as they are now.
    func reading(_ match: TextMatch) -> TextMatch {
        let size = Int64(byteCount())
        let start = min(Int64(match.start.bytes), size)
        let line = lineOf(transom.ByteOffset(value: start))
        var first = startOf(line)
        var last = visibleEnd(line)
        if last.value - first.value > Self.longestLine {
            let before: Int64 = 100
            let text = currentText()
            first = text.boundary(transom.ByteOffset(value: max(first.value, start - before)))
            last = text.boundary(transom.ByteOffset(value: min(last.value, first.value + Self.longestLine)))
        }
        let lineStart = ByteOffset(Int(first.value))
        return TextMatch(
            start: ByteOffset(Int(start)), end: ByteOffset(Int(min(Int64(match.end.bytes), size))),
            line: line.value, lineStart: lineStart,
            text: string(lineStart, max(ByteOffset(Int(last.value)), lineStart)),
            replacement: match.replacement
        )
    }
}
#endif
