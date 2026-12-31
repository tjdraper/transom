#if os(macOS)
import AppKit
import CoreText
import TransomCore

/// The fonts and colors of a Markdown preview: the settings' font for prose, and the editor's own for code.
///
/// It's safe to send, since nothing in it changes once it's made.
nonisolated struct MarkdownLook: @unchecked Sendable {
    struct CodeStyle {
        let color: NSColor
        let isBold: Bool
        let isItalic: Bool
    }

    /// How large code is beside text, which it would otherwise look larger than.
    static let codeScale: CGFloat = 13 / 14
    private static let usualTextSize: CGFloat = 14
    private static let headingScales: [CGFloat] = [2, 1.5, 1.25, 1.07, 1, 0.93]

    /// Of ordinary text, which every other size goes by.
    let textSize: CGFloat
    private let lineSpacing: CGFloat
    let background: NSColor
    let text: NSColor
    let secondary: NSColor
    let link: NSColor
    let border: NSColor
    /// Behind blocks of code, and the first row of a table.
    let codeBackground: NSColor
    let mark: NSColor
    let match: NSColor
    let selection: NSColor
    let cursor: NSColor
    let isEditing: Bool
    let code: EditorFont
    /// Nil for the system's.
    private let family: FontFamily?
    private let styles: [CodeStyle]

    @MainActor
    init(for view: NSView, tabColumns: Int, isEditing: Bool = false) {
        self.isEditing = isEditing
        let theme = EditorTheme.current(for: view), settings = Settings.shared.display.preview
        textSize = settings.size
        lineSpacing = settings.lineSpacing
        family = settings.fontName.flatMap(FontLibrary.shared.proseFamily)
        func color(_ color: CGColor) -> NSColor {
            NSColor(cgColor: color) ?? .textColor
        }
        background = color(theme.background)
        text = color(theme.text)
        secondary = color(theme.style(.Comment).color)
        link = color(theme.style(.Link).color)
        border = color(theme.guide)
        codeBackground = color(theme.gutter)
        mark = color(theme.match)
        match = color(theme.match)
        selection = color(theme.selection)
        cursor = color(theme.cursor)
        code = .current(tabColumns: tabColumns, size: settings.size * Self.codeScale)
        styles = (0 ... transom.StyleId.Code.rawValue).compactMap(transom.StyleId.init).map { id in
            let style = theme.style(id)
            return CodeStyle(color: color(style.color), isBold: style.isBold, isItalic: style.isItalic)
        }
    }

    /// What goes between two lines of a size, besides the font's own height.
    func roomBetweenLines(size: CGFloat) -> CGFloat {
        let font = prose(size: size, isBold: false, isItalic: false)
        return (font.ascender - font.descender + font.leading) * (lineSpacing - 1)
    }

    /// Room that's right beside text of the usual size, for this one.
    func scaled(_ room: CGFloat) -> CGFloat {
        (room * textSize / Self.usualTextSize).rounded()
    }

    func style(_ id: transom.StyleId) -> CodeStyle {
        styles[Int(id.rawValue)]
    }

    func size(ofHeading level: Int) -> CGFloat {
        textSize * Self.headingScales[min(max(level, 1), Self.headingScales.count) - 1]
    }

    func prose(size: CGFloat, isBold: Bool, isItalic: Bool) -> NSFont {
        if let family {
            // Not every family has every face.
            let font = family.font(size: size, isBold: isBold, isItalic: isItalic, hasLigatures: true)
                ?? family.font(size: size, isBold: isBold, hasLigatures: true)
                ?? family.font(size: size, hasLigatures: true)
            if let font {
                return font as NSFont
            }
        }
        let font = NSFont.systemFont(ofSize: size, weight: isBold ? .semibold : .regular)
        guard isItalic else {
            return font
        }
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font
    }

    func code(size: CGFloat?, isBold: Bool, isItalic: Bool) -> NSFont {
        let face = code.face(isBold: isBold, isItalic: isItalic)
        guard let size else {
            return face as NSFont
        }
        return CTFontCreateCopyWithAttributes(face, size, nil, nil) as NSFont
    }

    /// The colors GitHub has for each, which the system has too.
    func color(of alert: transom.PreviewAlert) -> NSColor {
        switch alert {
        case .Tip: .systemGreen
        case .Important: .systemPurple
        case .Warning: .systemOrange
        case .Caution: .systemRed
        default: .systemBlue
        }
    }
}
#endif
