#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Text and images as they look within a line. `size` is nil in a block of code, which has the editor's.
nonisolated struct MarkdownRuns {
    typealias Attributes = [NSAttributedString.Key: Any]

    let preview: transom.MarkdownPreview
    let look: MarkdownLook

    func text(
        of run: transom.PreviewRun, size: CGFloat?, base: Attributes, isBold: Bool
    ) -> NSAttributedString {
        run.kind == .Image ? image(run, base) : NSAttributedString(
            string: string(of: run), attributes: attributes(of: run, size: size, base: base, isBold: isBold)
        )
    }

    private func string(of run: transom.PreviewRun) -> String {
        // It breaks the line, and not the paragraph.
        guard run.kind != .Break else {
            return "\u{2028}"
        }
        let bytes = UnsafeRawBufferPointer(start: preview.text() + Int(run.textStart), count: Int(run.textLength))
        // Bytes that aren't UTF-8 still show as something.
        // swiftlint:disable:next optional_data_string_conversion
        return String(decoding: bytes, as: UTF8.self)
    }

    private func attributes(
        of run: transom.PreviewRun, size: CGFloat?, base: Attributes, isBold: Bool
    ) -> Attributes {
        var attributes = base
        let isBold = isBold || run.has(.Bold), isItalic = run.has(.Italic)
        if run.kind == .Mark {
            attributes[.font] = look.prose(size: size ?? look.textSize, isBold: false, isItalic: false)
            attributes[.foregroundColor] = look.secondary
            attributes[.markdownHidden] = true
            return attributes
        }
        if run.kind == .Fence {
            attributes[.font] = look.code(size: nil, isBold: false, isItalic: false)
            attributes[.foregroundColor] = look.secondary
            return attributes
        }
        guard let size else {
            // A block of code.
            let style = look.style(run.code)
            attributes[.font] = look.code(
                size: nil, isBold: isBold || style.isBold, isItalic: isItalic || style.isItalic
            )
            attributes[.foregroundColor] = run.link >= 0 ? look.link : style.color
            addLink(run, to: &attributes)
            return attributes
        }
        attributes[.font] = font(of: run, size: size, isBold: isBold, isItalic: isItalic)
        if run.has(.Subscript) || run.has(.Superscript) {
            attributes[.baselineOffset] = run.has(.Subscript) ? -size * 0.18 : size * 0.35
        }
        if Self.hasBox(run) {
            attributes[.markdownBox] = MarkdownInlineBox(
                color: look.codeBackground, border: run.has(.Keyboard) ? look.border : nil
            )
        }
        attributes[.strikethroughStyle] = run.has(.Strikethrough) ? NSUnderlineStyle.single.rawValue : nil
        attributes[.underlineStyle] = run.has(.Underline) ? NSUnderlineStyle.single.rawValue : nil
        attributes[.backgroundColor] = run.has(.Mark) ? look.mark : nil
        addLink(run, to: &attributes)
        return attributes
    }

    static func hasBox(_ run: transom.PreviewRun) -> Bool {
        run.has(.Code) || run.has(.Keyboard)
    }

    private func font(of run: transom.PreviewRun, size: CGFloat, isBold: Bool, isItalic: Bool) -> NSFont {
        let isRaised = run.has(.Subscript) || run.has(.Superscript)
        let size = isRaised ? size * 0.75 : run.has(.Small) ? size * 0.85 : size
        // Code looks larger than prose of the same size.
        return Self.hasBox(run) ? look.code(size: size * MarkdownLook.codeScale, isBold: isBold, isItalic: isItalic)
            : look.prose(size: size, isBold: isBold, isItalic: isItalic)
    }

    private func addLink(_ run: transom.PreviewRun, to attributes: inout Attributes) {
        guard run.link >= 0 else {
            return
        }
        let link = preview.link(run.link)
        let address = String(link.address), title = String(link.title)
        // A click in text that's being edited only puts the cursor there. The way back from a footnote isn't in the
        // file, so that's still a link.
        let isAdded = !run.isVerbatim && run.source.start == run.source.end
        attributes[look.isEditing && !isAdded ? .markdownLink : .link] = MarkdownTarget(.address(address))
        attributes[.foregroundColor] = look.link
        attributes[.toolTip] = title.isEmpty ? address : "\(title)\n\(address)"
    }

    /// What an image is written with.
    func imageCode(_ run: transom.PreviewRun, base: Attributes) -> NSAttributedString {
        var attributes = base
        attributes[.font] = look.code(
            size: look.textSize * MarkdownLook.codeScale, isBold: false, isItalic: false
        )
        attributes[.foregroundColor] = look.secondary
        return NSAttributedString(string: string(of: run), attributes: attributes)
    }

    private func image(_ run: transom.PreviewRun, _ base: Attributes) -> NSAttributedString {
        let attachment = MarkdownImageAttachment(preview.image(run.image), look: look)
        let image = NSMutableAttributedString(attachment: attachment)
        var attributes = base
        addLink(run, to: &attributes)
        attributes[.markdownLink] = attributes[.markdownLink] ?? attributes[.link]
        attributes[.font] = look.prose(size: look.textSize, isBold: false, isItalic: false)
        if attributes[.toolTip] == nil, !attachment.title.isEmpty {
            attributes[.toolTip] = attachment.title
        }
        image.addAttributes(attributes, range: NSRange(location: 0, length: image.length))
        return image
    }
}
#endif
