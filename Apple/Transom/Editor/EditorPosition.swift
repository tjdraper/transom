#if os(macOS)
import CxxStdlib
import TransomCore

/// Where someone was in a file, kept by line so it still fits when the file has changed a little.
struct EditorPosition: Codable, Equatable {
    struct Place: Codable, Equatable {
        var line: Int64 = 0
        /// In UTF-16 units from the line's start.
        var column: Int64 = 0
    }

    var anchor = Place()
    var head = Place()
    var topLine: Int64 = 0
    var rowInTopLine: Double = 0
    /// The lines others are folded into. Nil in a record from before there was folding.
    var folded: [Int64]?
}

extension transom.DocumentView {
    func editorPosition(in document: transom.Document) -> EditorPosition {
        let selection = primarySelection()
        let folded = foldedLines().map(\.value)
        return EditorPosition(
            anchor: document.place(of: selection.anchor), head: document.place(of: selection.head),
            topLine: topLine().value, rowInTopLine: rowInTopLine(), folded: folded.isEmpty ? nil : folded
        )
    }

    func restore(_ position: EditorPosition, in document: transom.Document) {
        restoreSelection(of: position, in: document)
        showTop(of: position)
    }

    func restoreSelection(of position: EditorPosition, in document: transom.Document) {
        setSelection(document.offset(of: position.anchor), document.offset(of: position.head))
        for line in position.folded ?? [] {
            restoreFold(transom.LineIndex(value: line))
        }
    }

    func showTop(of position: EditorPosition) {
        scrollTo(transom.LineIndex(value: position.topLine), position.rowInTopLine)
    }
}

extension transom.Document {
    func place(of offset: transom.ByteOffset) -> EditorPosition.Place {
        let line = lineOf(offset)
        return EditorPosition.Place(line: line.value, column: utf16(offset).value - utf16(startOf(line)).value)
    }

    /// The nearest place there is, when the line or the column is past the end.
    func offset(of place: EditorPosition.Place) -> transom.ByteOffset {
        let line = transom.LineIndex(value: min(max(place.line, 0), lines() - 1))
        let units = utf16(startOf(line)).value + max(place.column, 0)
        return min(byte(transom.Utf16Offset(value: units)), visibleEnd(line))
    }
}
#endif
