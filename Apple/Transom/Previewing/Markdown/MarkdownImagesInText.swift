#if os(macOS)
import AppKit

nonisolated extension NSAttributedString.Key {
    /// What the file says a click on an image does, since a click on one from the internet loads it first.
    static let markdownLink = NSAttributedString.Key("transom.markdownLink")
}

extension MarkdownTextView {
    /// Shows an image as it is now, which has another size than the box that stood in for it. While it has to be asked
    /// for, a click on it loads `address`, and after that, it does what the file says. False when it isn't in the text.
    func show(_ attachment: MarkdownImageAttachment, loading address: String?) -> Bool {
        guard let textStorage else {
            return false
        }
        var places: [NSRange] = []
        textStorage.enumerateAttribute(
            .attachment, in: NSRange(location: 0, length: textStorage.length)
        ) { value, range, _ in
            if value as? NSTextAttachment === attachment {
                places.append(range)
            }
        }
        for place in places {
            let link = textStorage.attribute(.markdownLink, at: place.location, effectiveRange: nil)
            if let target = address.map({ MarkdownTarget(.loadImage($0)) }) ?? link {
                textStorage.addAttribute(.link, value: target, range: place)
            } else {
                textStorage.removeAttribute(.link, range: place)
            }
            textStorage.edited(
                .editedAttributes, range: tableRange(around: place, in: textStorage), changeInLength: 0
            )
        }
        if !places.isEmpty {
            settle()
        }
        return !places.isEmpty
    }

    /// All of the table that some text is in, since its columns share their room, or only the text.
    private func tableRange(around place: NSRange, in text: NSTextStorage) -> NSRange {
        let style = text.attribute(.paragraphStyle, at: place.location, effectiveRange: nil) as? NSParagraphStyle
        guard let table = style?.textBlocks.lazy.compactMap({ ($0 as? NSTextTableBlock)?.table }).first else {
            return place
        }
        (table as? MarkdownTable)?.refit()
        return text.range(of: table, at: place.location)
    }
}
#endif
