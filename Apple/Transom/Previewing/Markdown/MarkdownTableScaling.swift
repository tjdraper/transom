#if os(macOS)
import AppKit

nonisolated extension NSAttributedString.Key {
    /// The font that some of a table's text has when there's room for it.
    static let markdownFullFont = NSAttributedString.Key("transom.markdownFullFont")
}

nonisolated extension NSAttributedString {
    func scaled(by scale: CGFloat) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: self)
        result.scale(NSRange(location: 0, length: length), by: scale)
        return result
    }
}

nonisolated extension NSAttributedString {
    /// Where a table is, which was at `place` when it was laid out. The text can have changed since, and then it's
    /// somewhere else, or gone.
    fileprivate func place(of table: NSTextTable, near place: Int) -> NSRange? {
        func isThere(_ style: Any?) -> Bool {
            (style as? NSParagraphStyle)?.textBlocks.contains { ($0 as? NSTextTableBlock)?.table === table } == true
        }
        var found = place < length && isThere(attribute(.paragraphStyle, at: place, effectiveRange: nil)) ? place : nil
        if found == nil {
            enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: length)) { style, range, stop in
                if isThere(style) {
                    found = range.location
                    stop.pointee = true
                }
            }
        }
        return found.map { range(of: table, at: $0) }
    }
}

nonisolated extension NSMutableAttributedString {
    /// Makes text smaller than it would be, or as large as that again.
    func scale(_ range: NSRange, by scale: CGFloat) {
        enumerateAttributes(in: range) { attributes, range, _ in
            guard let full = (attributes[.markdownFullFont] ?? attributes[.font]) as? NSFont else {
                return
            }
            let font = scale == 1 ? full : NSFont(descriptor: full.fontDescriptor, size: full.pointSize * scale)
            addAttributes([.markdownFullFont: full, .font: font ?? full], range: range)
        }
    }
}

extension MarkdownTextView {
    /// Gives the tables that are too narrow for their longest words smaller text, and the others their own again.
    func scaleTables() {
        guard let textStorage, let textContainer, let manager = layoutManager as? MarkdownLayoutManager else {
            return
        }
        // One in a cell of another has other room once that has changed.
        for _ in 0 ..< 3 where !manager.tablesToScale.isEmpty {
            let tables = manager.tablesToScale
            manager.tablesToScale = []
            textStorage.beginEditing()
            for (table, place) in tables where table.scale != table.fittingScale {
                if let range = textStorage.place(of: table, near: place) {
                    table.scale = table.fittingScale
                    textStorage.scale(range, by: table.scale)
                }
            }
            textStorage.endEditing()
            manager.ensureLayout(for: textContainer)
        }
        manager.tablesToScale = []
    }
}
#endif
