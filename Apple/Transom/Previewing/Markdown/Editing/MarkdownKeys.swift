#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Keys that go by the blocks on screen, and so do something else here than in the code.
extension MarkdownEditingView {
    static let deletions: [Selector: Selector] = [
        #selector(deleteWordBackward(_:)): #selector(moveWordLeftAndModifySelection(_:)),
        #selector(deleteWordForward(_:)): #selector(moveWordRightAndModifySelection(_:)),
        #selector(deleteToBeginningOfLine(_:)): #selector(moveToLeftEndOfLineAndModifySelection(_:)),
        #selector(deleteToBeginningOfParagraph(_:)): #selector(moveToBeginningOfParagraphAndModifySelection(_:)),
        #selector(deleteToEndOfLine(_:)): #selector(moveToRightEndOfLineAndModifySelection(_:)),
        #selector(deleteToEndOfParagraph(_:)): #selector(moveToEndOfParagraphAndModifySelection(_:)),
        #selector(deleteBackwardByDecomposingPreviousCharacter(_:)): #selector(moveLeftAndModifySelection(_:)),
    ]

    private func blocks(at place: Int) -> [NSTextBlock] {
        guard let textStorage, place < textStorage.length else {
            return []
        }
        let style = textStorage.attribute(.paragraphStyle, at: place, effectiveRange: nil) as? NSParagraphStyle
        return style?.textBlocks ?? []
    }

    func cell(at place: Int) -> NSTextTableBlock? {
        blocks(at: place).lazy.compactMap { $0 as? NSTextTableBlock }.last
    }

    /// Whether changing some text would take what's between two cells with it.
    func leavesCell(_ range: NSRange) -> Bool {
        range.length > 0 && cell(at: range.location) !== cell(at: NSMaxRange(range))
    }

    private var isInCode: Bool {
        blocks(at: selectedRange().location).last is MarkdownCodeBox
    }

    func startParagraph() {
        editing?.settle()
        if leavesCell(selectedRange()) {
            NSSound.beep()
        } else if cell(at: selectedRange().location) != nil {
            super.doCommand(by: #selector(moveDown(_:)))
        } else if isInCode {
            editing?.change { $0.insertNewline() }
        } else {
            editing?.change { $0.insertParagraph() }
        }
    }

    func breakLine() {
        editing?.settle()
        if leavesCell(selectedRange()) {
            NSSound.beep()
        } else if cell(at: selectedRange().location) != nil {
            editing?.change { $0.insertText(std.string("<br>")) }
        } else if isInCode {
            editing?.change { $0.insertNewline() }
        } else {
            editing?.change { $0.insertLineBreak() }
        }
    }

    func tab(isBackward: Bool) {
        editing?.settle()
        let line = shownText.paragraphRange(for: NSRange(location: selectedRange().location, length: 0))
        if let table = cell(at: line.location)?.table {
            let next = isBackward ? line.location - 1 : NSMaxRange(line)
            guard next >= 0, cell(at: next)?.table === table else {
                return
            }
            let start = shownText.paragraphRange(for: NSRange(location: next, length: 0))
            setSelectedRange(NSRange(location: start.location, length: max(start.length - 1, 0)))
            scrollRangeToVisible(selectedRange())
        } else if isInCode {
            editing?.change { isBackward ? $0.outdentLines() : $0.insertIndent() }
        } else {
            var isMoved = false
            editing?.change { isMoved = isBackward ? $0.outdentItems() : $0.indentItems() }
            if !isMoved {
                NSSound.beep()
            }
        }
    }

    func remove(by selecting: Selector) {
        editing?.settle()
        if selectedRange().length == 0 {
            super.doCommand(by: selecting)
        }
        if selectedRange().length > 0 {
            removeBackward()
        }
    }

    func removeBackward() {
        editing?.settle()
        guard let editing, let canvas, let parts = editing.preview?.parts else {
            return
        }
        let range = selectedRange()
        guard range.length == 0 else {
            if leavesCell(range) {
                NSSound.beep()
            } else {
                editing.change { $0.removeBackward() }
            }
            return
        }
        let place = range.location
        let source = Int(canvas.textView.primarySelection().head.value)
        if isHeadingMark(at: place), let marks = parts.piece(beside: place, isBefore: false) {
            // In front of a heading's marks, which would only be text at the end of the paragraph above.
            remove(marks.source) { _ in true }
        } else if !isHeadingMark(at: place - 1), let start = blockTextStart(around: place) {
            var isRemoved = false
            editing.change { isRemoved = $0.removeBlockMark(.init(value: Int64(start))) }
            if !isRemoved {
                editing.change { $0.removeBackward() }
            }
        } else if place == shownText.paragraphRange(for: range).location {
            guard place > 0, cell(at: place) == nil, let before = parts.source(at: place - 1, in: shownText) else {
                return
            }
            // What's between two paragraphs goes as one, since none of it shows.
            remove(before ..< max(before, source)) { between in
                between.allSatisfy { $0.isWhitespace || $0 == ">" }
            }
        } else if let piece = parts.piece(beside: place, isBefore: true),
                  !piece.isVerbatim || isHeadingMark(at: place - 1) {
            remove(piece.source) { _ in true }
        } else {
            editing.change { $0.removeBackward() }
        }
    }

    private func isHeadingMark(at place: Int) -> Bool {
        guard let textStorage, place >= 0, place < textStorage.length else {
            return false
        }
        return textStorage.attribute(.markdownHeadingMark, at: place, effectiveRange: nil) != nil
    }

    /// Where a line's text starts in the file, for a place in what an item or a quote starts with, or right after it.
    private func blockTextStart(around place: Int) -> Int? {
        let line = shownText.paragraphRange(for: NSRange(location: place, length: 0))
        guard let textStorage, line.length > 0, line.location < textStorage.length else {
            return nil
        }
        var marks = NSRange()
        guard textStorage.attribute(
            .markdownBlockMark, at: line.location, longestEffectiveRange: &marks, in: line
        ) != nil, place <= NSMaxRange(marks) else {
            return nil
        }
        return editing?.preview?.parts.source(at: NSMaxRange(marks), in: shownText)
    }

    /// Removes some of the file, or only the character before the cursor when that isn't what was meant.
    private func remove(_ range: Range<Int>, if isMeant: (String) -> Bool) {
        guard let editing, let canvas else {
            return
        }
        let bytes = transom.ByteRange(
            start: .init(value: Int64(range.lowerBound)), end: .init(value: Int64(range.upperBound))
        )
        let removed = String(canvas.document.currentText().string(bytes))
        let isWhole = !removed.isEmpty && isMeant(removed)
        editing.change { isWhole ? $0.replace(bytes, std.string("")) : $0.removeBackward() }
    }
}
#endif
