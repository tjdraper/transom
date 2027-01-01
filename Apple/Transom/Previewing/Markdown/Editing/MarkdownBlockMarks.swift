#if os(macOS)
import AppKit
import TransomCore

/// What's written in front of a block's text, such as `-`, `>`, and `#`, for editing.
nonisolated extension MarkdownDraft {
    private var look: MarkdownLook {
        runs.look
    }

    private var plainFont: NSFont {
        look.prose(size: look.textSize, isBold: false, isItalic: false)
    }

    /// Adds a bullet, a number, or a box. `item` is what it's of, and `block` the text after it, when they're to be
    /// edited.
    func addMarker(_ marker: NSAttributedString, of item: transom.PreviewBlock?, before block: transom.PreviewBlock?) {
        let tab = NSAttributedString(string: "\t", attributes: [.font: plainFont])
        // What a footnote is written with starts at the edge of the text, without the tab.
        let isFootnote = item?.kind == .Footnote
        let start = length
        text.append(tab)
        let from = isFootnote ? start : length
        text.append(marker)
        // A task has its box whether the cursor is there or not.
        guard let block, let item, item.markLength > 0, item.task == .None else {
            text.append(tab)
            return
        }
        text.addAttribute(.markdownBullet, value: true, range: NSRange(location: from, length: length - from))
        addMark(of: item, before: block, font: plainFont)
        let after = length
        text.append(tab)
        addStandIn(from: after, for: .init(start: item.mark.end, end: item.textStart))
    }

    /// Adds the `>` of a quote whose first line this is.
    func addMark(of quote: transom.PreviewBlock, before block: transom.PreviewBlock, size: CGFloat) {
        guard quote.textStart == block.source.start else {
            return
        }
        addMark(of: quote, before: block, font: look.prose(size: size, isBold: false, isItalic: false))
        guard quote.textStart > quote.mark.end else {
            return
        }
        let after = length
        text.append(NSAttributedString(string: " ", attributes: [
            .font: plainFont, .markdownHidden: true, .markdownWithMark: true,
        ]))
        addStandIn(from: after, for: .init(start: quote.mark.end, end: quote.textStart))
    }

    /// It shows while the cursor is in it, or in the text after it.
    private func addMark(of block: transom.PreviewBlock, before inside: transom.PreviewBlock, font: NSFont) {
        let from = length
        let bytes = UnsafeRawBufferPointer(
            start: runs.preview.text() + Int(block.markStart), count: Int(block.markLength)
        )
        // swiftlint:disable:next optional_data_string_conversion
        text.append(NSAttributedString(string: String(decoding: bytes, as: UTF8.self), attributes: [
            .font: font, .foregroundColor: look.secondary, .markdownHidden: true,
        ]))
        let end = max(inside.source.end, block.mark.end)
        pieces.append(MarkdownPart.Piece(
            place: NSRange(location: from, length: length - from), source: source(block.mark), isVerbatim: true,
            span: source(.init(start: block.mark.start, end: end))
        ))
    }

    /// Takes note that what was added since `place` stands for something else in the file.
    private func addStandIn(from place: Int, for range: transom.ByteRange) {
        pieces.append(MarkdownPart.Piece(
            place: NSRange(location: place, length: length - place), source: source(range), isVerbatim: false
        ))
    }

    /// Takes note that all that was added since `place` is in front of the text.
    func noteBlockMarks(from place: Int) {
        if length > place {
            text.addAttribute(.markdownBlockMark, value: true, range: NSRange(location: place, length: length - place))
        }
    }

    /// Tells a heading's `#` from the other marks, since Backspace takes all of it.
    func noteHeadingMark(at place: Int) {
        if let mark = pieces.last(where: { $0.place.location == place }), mark.span != nil,
           text.attributedSubstring(from: mark.place).string.hasPrefix("#") {
            text.addAttribute(.markdownHeadingMark, value: true, range: mark.place)
        }
    }
}
#endif
