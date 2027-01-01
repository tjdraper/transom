#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Keys that go by the blocks on screen, and so do something else here than in the code.
extension MarkdownEditingView {
    static let deletions: [Selector: Selector] = [
        #selector(deleteForward(_:)): #selector(moveRightAndModifySelection(_:)),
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
        place == .Code
    }

    /// What the core goes by for each key.
    var place: transom.PreviewPlace {
        place(at: selectedRange().location)
    }

    func place(at location: Int) -> transom.PreviewPlace {
        if let box = blocks(at: location).last as? MarkdownCodeBox {
            return box.isWritten ? .Written : .Code
        }
        return cell(at: location) != nil ? .Cell : .Text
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

    /// The same for a key that does something at each of several cursors.
    private func attemptAtEach(_ act: (transom.DocumentView, transom.PreviewPlace) -> Bool) {
        let places = editing?.places ?? []
        attempt { textView in
            textView.atEachCursor { act(textView, places[$0]) }
        }
    }

    func startParagraph() {
        editing?.settle()
        guard editing?.hasSeveral != true else {
            attemptAtEach { $0.insertParagraph($1) }
            return
        }
        let place = place
        if !attempt(isQuiet: place == .Cell, { $0.insertParagraph(place) }), place == .Cell {
            super.doCommand(by: #selector(moveDown(_:)))
        }
    }

    func breakLine() {
        editing?.settle()
        guard editing?.hasSeveral != true else {
            attemptAtEach { $0.insertLineBreak($1) }
            return
        }
        attempt { $0.insertLineBreak(place) }
    }

    func tab(isBackward: Bool) {
        editing?.settle()
        func act(_ textView: transom.DocumentView, _ place: transom.PreviewPlace) -> Bool {
            switch place {
            case .Cell: return textView.goToCell(isBackward)
            case .Code, .Written: return textView.indentCode(isBackward, place)
            default: break
            }
            return isBackward ? textView.outdentItems() : textView.indentItems()
        }
        if editing?.hasSeveral == true {
            attemptAtEach(act)
        } else {
            let place = place
            attempt(isQuiet: place == .Cell) { act($0, place) }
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
        if editing?.hasSeveral == true {
            editing?.moveEach(by: selecting, isOnlyCursors: true)
        } else if selectedRange().length == 0 {
            super.doCommand(by: selecting)
        }
        if selectedRange().length > 0 || editing?.hasSeveral == true {
            removeBackward()
        }
    }

    func removeBackward() {
        editing?.settle()
        guard let editing else {
            return
        }
        guard editing.hasSeveral else {
            attempt(removal(of: editing.canvas.textView.primarySelection(), at: selectedRange()))
            return
        }
        let removals = editing.spans.map { removal(of: $0, at: editing.place(of: $0)) }
        attempt { textView in
            textView.atEachCursor { removals[$0](textView) }
        }
    }

    /// What Backspace does with some of the file selected, or for a cursor, which goes by what's in front of it on
    /// screen. Returns whether it can be done.
    private func removal(of span: transom.SelectionSpan, at range: NSRange) -> (transom.DocumentView) -> Bool {
        let kind = place(at: range.location)
        guard let parts = editing?.preview?.parts, range.length == 0, span.anchor == span.head else {
            return { $0.removeInPreview(kind) }
        }
        let isAtLineStart = range.location == shownText.paragraphRange(for: range).location
        let isWhole = parts.piece(beside: range.location, isBefore: true).map { !$0.isVerbatim } == true
        let inText = removalInText(of: span.head, at: range.location, isAtLineStart: isAtLineStart)
        guard [.Code, .Written].contains(kind) || (kind == .Cell && (isAtLineStart || !isWhole)) else {
            return inText
        }
        return { textView in
            // At the start of a cell, nothing is as it should be.
            textView.removeInPreview(kind) || (isAtLineStart && (kind == .Cell || inText(textView)))
        }
    }

    private func removalInText(
        of source: transom.ByteOffset, at place: Int, isAtLineStart: Bool
    ) -> (transom.DocumentView) -> Bool {
        guard let parts = editing?.preview?.parts else {
            return { _ in false }
        }
        if isHeadingMark(at: place), let marks = parts.piece(beside: place, isBefore: false) {
            // In front of a heading's marks, which would only be text at the end of the paragraph above.
            return removal(ofAll: marks.source)
        }
        if !isHeadingMark(at: place - 1), let start = blockTextStart(around: place) {
            let start = transom.ByteOffset(value: Int64(start))
            let isInMark = parts.piece(beside: place, isBefore: true)?.isMark == true
            return { textView in
                if textView.removeBlockMark(start) || textView.removeEmptyFootnote(start) {
                    return true
                }
                // The name of a footnote.
                return isInMark && textView.removeInPreview(.Text)
            }
        }
        if isAtLineStart {
            guard place > 0, let before = parts.source(at: place - 1, in: shownText) else {
                return { _ in true }
            }
            // What's between two paragraphs goes as one, since none of it shows.
            let between = transom.ByteRange(
                start: .init(value: Int64(before)), end: .init(value: max(Int64(before), source.value))
            )
            return { textView in
                textView.joinInPreview(between)
                return true
            }
        }
        if let piece = parts.piece(beside: place, isBefore: true), !piece.isVerbatim || isHeadingMark(at: place - 1) {
            return removal(ofAll: piece.source)
        }
        let kind = self.place(at: place)
        return { $0.removeInPreview(kind) }
    }

    /// Takes all of something at once, such as a line break.
    private func removal(ofAll range: Range<Int>) -> (transom.DocumentView) -> Bool {
        let bytes = transom.ByteRange(
            start: .init(value: Int64(range.lowerBound)), end: .init(value: Int64(range.upperBound))
        )
        return { textView in
            if range.isEmpty {
                textView.removeBackward()
            } else {
                textView.replace(bytes, std.string(""))
            }
            return true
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
}

extension transom.DocumentView {
    /// Does something at each cursor by itself, as one undo step. True when it could be done at any of them.
    func atEachCursor(_ act: (Int) -> Bool) -> Bool {
        var isDone = false
        let count = selectionCount()
        startEachCursor()
        for index in (0 ..< count).reversed() {
            goToCursor(index)
            isDone = act(Int(index)) || isDone
        }
        finishEachCursor()
        return isDone
    }
}
#endif
