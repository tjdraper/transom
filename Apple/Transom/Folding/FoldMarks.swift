#if os(macOS)
import QuartzCore
import TransomCore

/// The arrows in the gutter that fold a block and open it, and what stands in for the lines that are folded.
final class FoldMarks {
    /// The arrows' part of the gutter, with the space around it.
    static let gutterWidth: CGFloat = 16

    let layer = CALayer()
    let gutterLayer = CALayer()
    /// Whether the pointer is over the gutter, which is when the arrows of what isn't folded show.
    var isPointedAt = false
    private let closed = CAShapeLayer()
    private let open = CAShapeLayer()
    private let pills = CAShapeLayer()
    private let dots = CAShapeLayer()
    private var placeholders: [(rect: CGRect, line: transom.LineIndex)] = []

    init() {
        layer.addSublayer(pills)
        layer.addSublayer(dots)
        for arrows in [open, closed] {
            arrows.fillColor = nil
            arrows.lineWidth = 1.5
            arrows.lineCap = .round
            arrows.lineJoin = .round
            gutterLayer.addSublayer(arrows)
        }
    }

    func show(on surface: EditorSurface) {
        let closedPath = CGMutablePath()
        let openPath = CGMutablePath()
        let pillPath = CGMutablePath()
        let dotPath = CGMutablePath()
        placeholders.removeAll(keepingCapacity: true)
        let x = surface.foldsRight - 5
        for fragment in surface.placed {
            let middle = fragment.rowTop + surface.font.rowHeight / 2
            if fragment.info.startsLine, fragment.info.isFolded {
                closedPath.addLines(between: [
                    CGPoint(x: x - 1.5, y: middle - 3.5), CGPoint(x: x + 2, y: middle),
                    CGPoint(x: x - 1.5, y: middle + 3.5),
                ])
            } else if fragment.info.startsLine, fragment.info.canFold, isPointedAt {
                openPath.addLines(between: [
                    CGPoint(x: x - 3.5, y: middle - 1.5), CGPoint(x: x, y: middle + 2),
                    CGPoint(x: x + 3.5, y: middle - 1.5),
                ])
            }
            if fragment.info.isFolded, fragment.info.endsLine, let end = surface.caretRect(at: fragment.info.end) {
                let height = (surface.font.rowHeight * 0.6).rounded()
                let pill = CGRect(
                    x: end.maxX + surface.font.cellWidth * 1.25, y: (middle - height / 2).rounded(),
                    width: surface.font.cellWidth * 3, height: height
                )
                placeholders.append((pill, fragment.info.line))
                let shown = pill.offsetBy(dx: -surface.gutterWidth, dy: 0)
                pillPath.addRoundedRect(in: shown, cornerWidth: height / 3, cornerHeight: height / 3)
                for step in [-5.0, 0, 5] {
                    dotPath.addEllipse(
                        in: CGRect(x: shown.midX + step - 1.1, y: shown.midY - 1.1, width: 2.2, height: 2.2)
                    )
                }
            }
        }
        closed.path = closedPath
        open.path = openPath
        pills.path = pillPath
        dots.path = dotPath
        closed.strokeColor = surface.theme.text
        open.strokeColor = surface.theme.lineNumber
        pills.fillColor = surface.theme.bracket
        dots.fillColor = surface.theme.text
    }

    /// The line to fold or open for a click there, or nil when it isn't on an arrow or a placeholder.
    func line(at point: CGPoint, on surface: EditorSurface) -> transom.LineIndex? {
        if let placeholder = placeholders.first(where: { $0.rect.insetBy(dx: -2, dy: -4).contains(point) }) {
            return placeholder.line
        }
        guard point.x < surface.foldsRight, point.x > surface.foldsRight - Self.gutterWidth + 4,
              let row = surface.fragment(inRowAt: point), row.info.startsLine,
              row.info.isFolded || row.info.canFold else {
            return nil
        }
        return row.info.line
    }

    var placeholderRects: [CGRect] {
        placeholders.map(\.rect)
    }
}
#endif
