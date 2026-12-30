#if os(macOS)
import AppKit
import CoreText
import TransomCore

/// The editor's colors, light and dark. C13 makes these a choice.
struct EditorTheme: Equatable {
    let isDark: Bool

    var background: CGColor { hex(0xFAF9F5, 0x1F1F1E) }
    var text: CGColor { hex(0x3D3929, 0xC9C7BC) }
    var cursor: CGColor { hex(0xC96442, 0xD17455) }
    var selection: CGColor { hex(0xC96442, 0xD17455, alpha: 0.22) }
    var bracket: CGColor { hex(0x3D3929, 0xC9C7BC, alpha: 0.18) }
    var gray: CGColor { hex(0x83827D, 0x6B6963) }
    var currentLine: CGColor { hex(0x3D3929, 0xC9C7BC, alpha: 0.05) }
    var guide: CGColor { hex(0x83827D, 0x6B6963, alpha: isDark ? 0.45 : 0.3) }
    var invisible: CGColor { hex(0x83827D, 0x6B6963, alpha: isDark ? 0.9 : 0.6) }
    var match: CGColor { hex(0xE0A53A, 0xE0A85C, alpha: isDark ? 0.3 : 0.38) }
    /// The part of the text that's searched, when it isn't all of it.
    var searched: CGColor { hex(0x3F7A6A, 0x86B5A6, alpha: 0.12) }
    var gutter: CGColor { hex(0xF2F0E9, 0x272726) }
    // Not the palette's own green, which is too close to its other colors for marks this small, and it has no blue.
    var added: CGColor { hex(0x3A9A48, 0x57A85F) }
    var modified: CGColor { hex(0x2F78C8, 0x4F94DC) }
    var removed: CGColor { hex(0xB05730, 0xF14746) }
    /// Stands in for text that's still to come.
    var missing: CGColor { hex(0x83827D, 0x6B6963, alpha: isDark ? 0.35 : 0.2) }

    /// Only a first choice of colors. C13 decides what each style gets.
    func color(for style: transom.StyleId) -> CGColor {
        switch style {
        case .Keyword, .Tag, .Heading: hex(0xC96442, 0xD17455)
        case .String, .Code: hex(0x5A7A3F, 0xA8B97F)
        case .Comment: gray
        case .Number, .Constant, .Escape: hex(0x8A4F70, 0xC49BB8)
        case .Type, .Attribute, .Annotation: hex(0xA66D1F, 0xE0A85C)
        case .Function, .Link: hex(0x3F7A6A, 0x86B5A6)
        case .Variable, .Parameter, .Property: hex(0xB05730, 0xE8A08A)
        default: text
        }
    }

    private func hex(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> CGColor {
        let value = isDark ? dark : light
        return CGColor(
            srgbRed: CGFloat(value >> 16 & 0xFF) / 255,
            green: CGFloat(value >> 8 & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }
}

nonisolated struct EditorFont {
    let font: CTFont
    let cellWidth: CGFloat
    let wideWidth: CGFloat
    let rowHeight: CGFloat
    let baseline: CGFloat
    let paragraphStyle: CTParagraphStyle

    let size: CGFloat
    let tabColumns: Int

    init(size: CGFloat, tabColumns: Int = 4) {
        self.size = size
        self.tabColumns = tabColumns
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular) as CTFont
        self.font = font
        func width(_ string: String) -> CGFloat {
            let attributes = [kCTFontAttributeName: font] as CFDictionary
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, string as CFString, attributes))
            return CTLineGetTypographicBounds(line, nil, nil, nil)
        }
        cellWidth = width("0")
        wideWidth = width("日")
        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        rowHeight = ceil((ascent + descent) * 1.25)
        baseline = ((rowHeight - ascent - descent) / 2 + ascent).rounded()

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

    /// A few characters of the editor's own, such as a line's number.
    func shaped(_ string: String, color: CGColor) -> CTLine {
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color] as CFDictionary
        return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, string as CFString, attributes))
    }
}
#endif
