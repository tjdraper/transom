#if os(macOS)
import AppKit

nonisolated extension NSAttributedString.Key {
    /// On a mark that's in the text and takes up no room.
    static let markdownHidden = NSAttributedString.Key("transom.markdownHidden")
    /// On the `#` that a heading starts with.
    static let markdownHeadingMark = NSAttributedString.Key("transom.markdownHeadingMark")
}

/// Lays out hidden marks without any width.
///
/// They're still laid out, since AppKit takes a cell or a heading out of its box when the first character in it has no
/// place in the layout.
nonisolated final class MarkdownHiding: NSObject, NSLayoutManagerDelegate {
    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties: UnsafePointer<Int>, characterIndexes: UnsafePointer<Int>,
        font: NSFont, forGlyphRange range: NSRange
    ) -> Int {
        guard let text = manager.textStorage, range.length > 0 else {
            return 0
        }
        var changed: [Int]?
        var known = NSRange(location: 0, length: 0)
        var isHidden = false
        for index in 0 ..< range.length {
            let character = characterIndexes[index]
            if !NSLocationInRange(character, known) {
                isHidden = text.attribute(.markdownHidden, at: character, effectiveRange: &known) != nil
            }
            if isHidden {
                var properties = changed ?? Array(UnsafeBufferPointer(start: properties, count: range.length))
                properties[index] = NSLayoutManager.GlyphProperty.controlCharacter.rawValue
                changed = properties
            }
        }
        // AppKit does it by itself then.
        guard let changed else {
            return 0
        }
        manager.setGlyphs(
            glyphs, properties: changed, characterIndexes: characterIndexes, font: font, forGlyphRange: range
        )
        return range.length
    }

    func layoutManager(
        _ manager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt character: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        let isHidden = manager.textStorage?.attribute(.markdownHidden, at: character, effectiveRange: nil) != nil
        return isHidden ? .zeroAdvancement : action
    }
}
#endif
