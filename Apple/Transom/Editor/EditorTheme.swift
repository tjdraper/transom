#if os(macOS)
import AppKit
import CoreText

/// The editor's colors, light and dark. C10 makes these a choice.
struct EditorTheme: Equatable {
    let isDark: Bool

    var background: CGColor { hex(0xFAF9F5, 0x1F1F1E) }
    var text: CGColor { hex(0x3D3929, 0xC9C7BC) }
    var cursor: CGColor { hex(0xC96442, 0xD17455) }
    var selection: CGColor { hex(0xC96442, 0xD17455, alpha: 0.22) }
    var gray: CGColor { hex(0x83827D, 0x6B6963) }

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

    static let tabColumns = 4

    init(size: CGFloat) {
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

        var interval = cellWidth * CGFloat(Self.tabColumns)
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
}
#endif
