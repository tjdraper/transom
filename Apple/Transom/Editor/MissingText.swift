#if os(macOS)
import CoreText
import QuartzCore
import TransomCore

/// Shows that more is coming: a bar in place of each line that hasn't arrived, and after one that's only
/// partly here.
final class MissingText {
    private var bars: [CALayer] = []

    func show(
        in fragments: [EditorSurface.PlacedFragment], of parent: CALayer, left: CGFloat, font: EditorFont,
        color: CGColor
    ) {
        let height = (font.rowHeight * 0.5).rounded()
        let cut = fragments.filter(\.info.isCut)
        while bars.count < cut.count {
            let bar = CALayer()
            parent.addSublayer(bar)
            bars.append(bar)
        }
        for (bar, fragment) in zip(bars, cut) {
            // As uneven as lines are, and the same each time a line is drawn.
            let cells = 12 + fragment.info.line.value * 7919 % 53
            let start = fragment.x + CTLineGetTypographicBounds(fragment.line, nil, nil, nil)
            bar.backgroundColor = color
            bar.cornerRadius = height / 2
            bar.frame = CGRect(
                x: start - left, y: fragment.rowTop + ((font.rowHeight - height) / 2).rounded(),
                width: CGFloat(cells) * font.cellWidth, height: height
            )
            bar.isHidden = false
        }
        for bar in bars[cut.count...] {
            bar.isHidden = true
        }
    }
}
#endif
