#if os(macOS)
import AppKit

nonisolated extension NSTextBlock {
    private func set(_ width: CGFloat, _ layer: Layer, _ edge: NSRectEdge) {
        setWidth(width, type: .absoluteValueType, for: layer, edge: edge)
    }

    /// With a bar at its left.
    static func quote(color: NSColor) -> NSTextBlock {
        let box = NSTextBlock()
        box.set(4, .border, .minX)
        box.setBorderColor(color, for: .minX)
        box.set(14, .padding, .minX)
        return box
    }

    /// Only a line across.
    static func rule(color: NSColor) -> NSTextBlock {
        let box = NSTextBlock()
        box.set(6, .margin, .minY)
        box.set(2, .border, .minY)
        box.setBorderColor(color, for: .minY)
        return box
    }

    /// For a heading with a line below it.
    static func underline(color: NSColor) -> NSTextBlock {
        let box = NSTextBlock()
        box.set(12, .margin, .minY)
        box.set(5, .padding, .maxY)
        box.set(1, .border, .maxY)
        box.setBorderColor(color, for: .maxY)
        return box
    }
}

/// A block of code, with rounded corners.
nonisolated final class MarkdownCodeBox: NSTextBlock {
    private static let radius: CGFloat = 6
    /// Whether it's something that's edited as its code, and not a block of code.
    private(set) var isWritten = false

    convenience init(color: NSColor, isWritten: Bool = false) {
        self.init()
        self.isWritten = isWritten
        setWidth(12, type: .absoluteValueType, for: .padding)
        backgroundColor = color
    }

    override func drawBackground(
        withFrame frame: NSRect, in _: NSView?, characterRange _: NSRange, layoutManager _: NSLayoutManager
    ) {
        backgroundColor?.setFill()
        let margins = NSEdgeInsets(
            top: width(for: .margin, edge: .minY), left: width(for: .margin, edge: .minX),
            bottom: width(for: .margin, edge: .maxY), right: width(for: .margin, edge: .maxX)
        )
        let box = NSRect(
            x: frame.minX + margins.left, y: frame.minY + margins.top,
            width: max(frame.width - margins.left - margins.right, 0),
            height: max(frame.height - margins.top - margins.bottom, 0)
        )
        NSBezierPath(roundedRect: box, xRadius: Self.radius, yRadius: Self.radius).fill()
    }
}

/// What's drawn behind code or a key within a line.
nonisolated final class MarkdownInlineBox: NSObject, Sendable {
    let color: NSColor
    /// For a key, which has a line around it.
    let border: NSColor?

    init(color: NSColor, border: NSColor? = nil) {
        self.color = color
        self.border = border
    }

    override func isEqual(_ other: Any?) -> Bool {
        guard let other = other as? MarkdownInlineBox else {
            return false
        }
        return other.color == color && other.border == border
    }

    override var hash: Int {
        color.hash
    }
}

nonisolated extension NSAttributedString.Key {
    static let markdownBox = NSAttributedString.Key("transom.markdownBox")
}

/// Draws the boxes behind code and keys, which only NSLayoutManager knows the places of.
nonisolated final class MarkdownLayoutManager: NSLayoutManager {
    private static let radius: CGFloat = 4

    /// The tables whose text has to have another size, with where each is. It can only change once the text is laid
    /// out.
    var tablesToScale: [(MarkdownTable, place: Int)] = []

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphs, at: origin)
        guard let textStorage else {
            return
        }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        textStorage.enumerateAttribute(.markdownBox, in: characters) { value, range, _ in
            guard let box = value as? MarkdownInlineBox else {
                return
            }
            draw(box, behind: range, at: origin)
        }
    }

    private func draw(_ box: MarkdownInlineBox, behind characters: NSRange, at origin: NSPoint) {
        let glyphs = glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        guard glyphs.length > 0,
              let container = textContainer(forGlyphAt: glyphs.location, effectiveRange: nil),
              let font = textStorage?.attribute(.font, at: characters.location, effectiveRange: nil) as? NSFont else {
            return
        }
        enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, lineGlyphs, _ in
            let shown = NSIntersectionRange(lineGlyphs, glyphs)
            guard shown.length > 0 else {
                return
            }
            var rect = self.boundingRect(forGlyphRange: shown, in: container)
            // As tall as the letters, and not as the line.
            let baseline = line.minY + self.location(forGlyphAt: shown.location).y
            rect.origin.y = baseline - font.ascender - 1
            rect.size.height = font.ascender - font.descender + 2
            let path = NSBezierPath(
                // It ends in the room that's left after the text.
                roundedRect: NSRect(
                    x: rect.minX - 2.5 + origin.x, y: rect.minY + origin.y, width: rect.width + 1, height: rect.height
                ),
                xRadius: Self.radius, yRadius: Self.radius
            )
            box.color.setFill()
            path.fill()
            if let border = box.border {
                border.setStroke()
                path.stroke()
            }
        }
    }
}
#endif
