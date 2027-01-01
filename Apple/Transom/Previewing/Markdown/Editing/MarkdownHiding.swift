#if os(macOS)
import AppKit

nonisolated extension NSAttributedString.Key {
    /// On a mark that's in the text and takes up no room.
    static let markdownHidden = NSAttributedString.Key("transom.markdownHidden")
    /// On what an item or a quote starts with, its bullet included, up to its text.
    static let markdownBlockMark = NSAttributedString.Key("transom.markdownBlockMark")
    /// On a bullet, or a footnote's number, that's only there while the mark it stands for is hidden.
    static let markdownBullet = NSAttributedString.Key("transom.markdownBullet")
    /// On the space after a mark, which shows when it does.
    static let markdownWithMark = NSAttributedString.Key("transom.markdownWithMark")
    /// On the `#` that a heading starts with.
    static let markdownHeadingMark = NSAttributedString.Key("transom.markdownHeadingMark")
}

nonisolated extension NSAttributedString {
    /// Whether a character is one of the marks, hidden or not, and not of the text.
    func isMark(at place: Int) -> Bool {
        let marks: [Key] = [.markdownHidden, .markdownBlockMark, .markdownHeadingMark]
        let attributes = attributes(at: place, effectiveRange: nil)
        return marks.contains { attributes[$0] != nil }
    }
}

extension NSTextStorage {
    /// Puts some text in place of other, looking like what's before it, or like what's after a mark or a new line.
    func type(_ added: String, over place: NSRange) {
        let before = place.location - 1
        let isAfterText = before >= 0 && (string as NSString).character(at: before) != 0x0A && !isMark(at: before)
        var attributes = attributes(at: isAfterText ? before : place.location, effectiveRange: nil)
        attributes[.attachment] = nil
        attributes[.markdownHidden] = nil
        replaceCharacters(in: place, with: NSAttributedString(string: added, attributes: attributes))
    }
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

    // AppKit puts all of the room between lines below the text, where the cursor and a selection take it in too. Half
    // of it belongs above, as in the code.
    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ manager: NSLayoutManager, shouldSetLineFragmentRect _: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect _: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
        in _: NSTextContainer, forGlyphRange glyphs: NSRange
    ) -> Bool {
        let character = manager.characterIndexForGlyph(at: glyphs.location)
        guard let text = manager.textStorage, character < text.length,
              let style = text.attribute(.paragraphStyle, at: character, effectiveRange: nil) as? NSParagraphStyle,
              style.lineSpacing > 0 else {
            return false
        }
        baselineOffset.pointee += (style.lineSpacing / 2).rounded()
        return true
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
