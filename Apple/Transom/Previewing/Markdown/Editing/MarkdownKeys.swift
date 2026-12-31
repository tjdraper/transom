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

    /// Whether what's selected starts in one cell or block of code and ends outside of it.
    var isAcrossBlocks: Bool {
        let range = selectedRange()
        guard range.length > 0 else {
            return false
        }
        let ends = [range.location, NSMaxRange(range)].map { place in
            blocks(at: place).last { $0 is MarkdownCodeBox || $0 is NSTextTableBlock }
        }
        return ends[0] !== ends[1]
    }

    private var isInCode: Bool {
        blocks(at: selectedRange().location).last is MarkdownCodeBox
    }

    /// What the core goes by for each key.
    var place: transom.PreviewPlace {
        cell(at: selectedRange().location) != nil ? .Cell : isInCode ? .Code : .Text
    }

    /// Does something that the core may not be able to do without breaking a table or a block of code.
    @discardableResult
    func attempt(isQuiet: Bool = false, _ change: (transom.DocumentView) -> Bool) -> Bool {
        var isDone = false
        editing?.change { isDone = change($0) }
        if !isDone, !isQuiet {
            NSSound.beep()
        }
        return isDone
    }

    func startParagraph() {
        editing?.settle()
        let place = place
        if !attempt(isQuiet: place == .Cell, { $0.insertParagraph(place) }), place == .Cell {
            super.doCommand(by: #selector(moveDown(_:)))
        }
    }

    func breakLine() {
        editing?.settle()
        attempt { $0.insertLineBreak(place) }
    }

    func tab(isBackward: Bool) {
        editing?.settle()
        switch place {
        case .Cell: attempt(isQuiet: true) { $0.goToCell(isBackward) }
        case .Code: attempt { $0.indentCode(isBackward) }
        default: attempt { isBackward ? $0.outdentItems() : $0.indentItems() }
        }
    }

    /// Goes to a place that isn't on screen until the cursor is there, which AppKit can't know of: a fence, or the
    /// empty line below a block of code that ends the file. False when it's for AppKit.
    func movesToHidden(by selector: Selector) -> Bool {
        switch selector {
        case #selector(moveDown(_:)):
            let line = shownText.paragraphRange(for: NSRange(location: selectedRange().location, length: 0))
            return isInCode && NSMaxRange(line) >= shownText.length && attempt(isQuiet: true) { $0.goBelowCode() }
        case #selector(moveToBeginningOfDocument(_:)):
            editing?.goToEnd(isStart: true)
            return true
        case #selector(moveToEndOfDocument(_:)):
            editing?.goToEnd(isStart: false)
            return true
        default:
            return false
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
        let range = selectedRange(), kind = place
        guard range.length == 0 else {
            attempt { $0.removeInPreview(kind) }
            return
        }
        let isAtLineStart = range.location == shownText.paragraphRange(for: range).location
        let isWhole = parts.piece(beside: range.location, isBefore: true).map { !$0.isVerbatim } == true
        if kind == .Code || (kind == .Cell && (isAtLineStart || !isWhole)) {
            let isDone = attempt(isQuiet: isAtLineStart) { $0.removeInPreview(kind) }
            if isDone || kind == .Cell || !isAtLineStart {
                return
            }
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
        } else if isAtLineStart {
            guard place > 0, let before = parts.source(at: place - 1, in: shownText) else {
                return
            }
            // What's between two paragraphs goes as one, since none of it shows.
            editing.change {
                $0.joinInPreview(.init(
                    start: .init(value: Int64(before)), end: .init(value: Int64(max(before, source)))
                ))
            }
        } else if let piece = parts.piece(beside: place, isBefore: true),
                  !piece.isVerbatim || isHeadingMark(at: place - 1) {
            remove(piece.source) { _ in true }
        } else {
            attempt { $0.removeInPreview(kind) }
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
