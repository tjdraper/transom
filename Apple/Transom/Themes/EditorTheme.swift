#if os(macOS)
import AppKit
import CoreText
import TransomCore

/// A theme's colors, ready to draw with.
final class EditorTheme {
    /// The attributes that color a piece of code, and make it bold or italic.
    struct Style {
        let color: CGColor
        let isBold: Bool
        let isItalic: Bool
    }

    let background: CGColor
    let text: CGColor
    let cursor: CGColor
    let selection: CGColor
    let bracket: CGColor
    let currentLine: CGColor
    let guide: CGColor
    let invisible: CGColor
    let match: CGColor
    let searched: CGColor
    let gutter: CGColor
    let lineNumber: CGColor
    let added: CGColor
    let modified: CGColor
    let removed: CGColor
    let missing: CGColor
    private let styles: [Style]

    init(_ theme: transom.Theme) {
        func color(_ role: transom.ThemeRole) -> CGColor {
            theme.color(role).cgColor
        }
        background = color(.Background)
        text = color(.Text)
        cursor = color(.Cursor)
        selection = color(.Selection)
        bracket = color(.Bracket)
        currentLine = color(.CurrentLine)
        guide = color(.Guide)
        invisible = color(.Invisible)
        match = color(.Match)
        searched = color(.Searched)
        gutter = color(.Gutter)
        lineNumber = color(.LineNumber)
        added = color(.Added)
        modified = color(.Modified)
        removed = color(.Removed)
        missing = color(.Missing)
        styles = (0 ... transom.StyleId.Code.rawValue).compactMap(transom.StyleId.init).map { style in
            let color = theme.styleColor(style)
            return Style(color: color.cgColor, isBold: color.isBold, isItalic: color.isItalic)
        }
    }

    func style(_ id: transom.StyleId) -> Style {
        styles[Int(id.rawValue)]
    }

    /// The theme for a view, which follows the system's appearance.
    static func current(for view: NSView) -> EditorTheme {
        Themes.shared.current(isDark: view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }
}

extension transom.ThemeColor {
    var cgColor: CGColor {
        CGColor(
            srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: opacity
        )
    }
}
#endif
