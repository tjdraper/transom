#if os(macOS)
import AppKit
import CoreText

/// The font that code is drawn in, with what the layout has to know about it.
nonisolated struct EditorFont {
    let font: CTFont
    let cellWidth: CGFloat
    let wideWidth: CGFloat
    let rowHeight: CGFloat
    let baseline: CGFloat
    /// Room above and below the row for accents and scripts taller than it.
    let overhang: CGFloat
    let paragraphStyle: CTParagraphStyle
    let tabColumns: Int
    /// How far the text is from the bottom of its row, and from the top.
    let margin: CGFloat
    private let bold: CTFont
    private let italic: CTFont
    private let boldItalic: CTFont

    @MainActor
    init(_ family: FontFamily, _ choice: FontSettings.Choice, tabColumns: Int) {
        self.tabColumns = tabColumns
        func face(isBold: Bool = false, isItalic: Bool = false) -> CTFont? {
            family.font(
                size: choice.size, isBold: isBold, isItalic: isItalic, hasLigatures: choice.hasLigatures
            )
        }
        let font = face() ?? NSFont.monospacedSystemFont(ofSize: choice.size, weight: .regular)
        self.font = font
        cellWidth = Self.width("0", in: font)
        wideWidth = Self.width("日", in: font)
        // One that's wider would put everything after it out of place.
        func fitting(_ other: CTFont?) -> CTFont? {
            other.flatMap { abs(Self.width("0", in: $0) - Self.width("0", in: font)) < 0.01 ? $0 : nil }
        }
        bold = fitting(face(isBold: true)) ?? font
        italic = fitting(face(isItalic: true)) ?? font
        boldItalic = fitting(face(isBold: true, isItalic: true)) ?? bold
        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        rowHeight = ceil((ascent + descent) * choice.lineSpacing)
        margin = (rowHeight - ascent - descent) / 2
        baseline = (margin + ascent).rounded()
        overhang = max(4, ceil(choice.size * 0.3))

        var interval = cellWidth * CGFloat(tabColumns)
        var tabs = [] as CFArray
        paragraphStyle = withUnsafePointer(to: &interval) { intervalPointer in
            withUnsafePointer(to: &tabs) { tabsPointer in
                let settings = [
                    CTParagraphStyleSetting(
                        spec: .defaultTabInterval, valueSize: MemoryLayout<CGFloat>.size, value: intervalPointer),
                    CTParagraphStyleSetting(
                        spec: .tabStops, valueSize: MemoryLayout<CFArray>.size, value: tabsPointer),
                ]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
    }

    private static func width(_ string: String, in font: CTFont) -> CGFloat {
        let attributes = [kCTFontAttributeName: font] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, string as CFString, attributes))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    func face(isBold: Bool, isItalic: Bool) -> CTFont {
        switch (isBold, isItalic) {
        case (false, false): font
        case (true, false): bold
        case (false, true): italic
        case (true, true): boldItalic
        }
    }

    /// A few characters of the editor's own, such as a line's number.
    func shaped(_ string: String, color: CGColor) -> CTLine {
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color] as CFDictionary
        return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, string as CFString, attributes))
    }

    /// For code that AppKit draws, in rows like the editor's.
    func attributes(color: CGColor, alignment: NSTextAlignment = .natural) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.tabStops = []
        style.defaultTabInterval = cellWidth * CGFloat(tabColumns)
        style.minimumLineHeight = rowHeight
        style.maximumLineHeight = rowHeight
        style.lineBreakMode = .byCharWrapping
        return [
            .font: font as NSFont, .foregroundColor: NSColor(cgColor: color) ?? .textColor, .paragraphStyle: style,
            // AppKit puts all of the space between lines above the text.
            .baselineOffset: margin,
        ]
    }
}

extension EditorFont {
    /// The first font in the settings that's here, or the system's.
    /// `size` is for code outside of the editor, which goes with the text around it.
    static func current(tabColumns: Int, size: CGFloat? = nil) -> EditorFont {
        let fonts = Settings.shared.display.fonts
        var choice = fonts.indexInUse.map { fonts.chosen[$0] } ?? fonts.system
        choice.size = size ?? choice.size
        return EditorFont(choice.name.flatMap(FontLibrary.shared.family) ?? .system, choice, tabColumns: tabColumns)
    }
}

extension FontSettings {
    /// Which of the chosen fonts this Mac uses, or nil for the system's.
    var indexInUse: Int? {
        index(in: .shared)
    }

    func index(in library: FontLibrary) -> Int? {
        chosen.firstIndex { $0.name.flatMap(library.family) != nil }
    }
}
#endif
