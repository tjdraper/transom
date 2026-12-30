#if os(macOS)
import QuartzCore
import TransomCore

/// What's behind the text: the current line, the indent guides, and the ruler.
final class EditorBackdrop {
    let layer = CALayer()
    /// The current line goes on behind its number.
    let gutterLayer = CALayer()
    private let currentLine = CAShapeLayer()
    private let currentNumber = CAShapeLayer()
    private let guides = CAShapeLayer()
    private let ruler = CALayer()

    init() {
        for mark in [currentLine, ruler, guides] {
            layer.addSublayer(mark)
        }
        gutterLayer.addSublayer(currentNumber)
    }

    func show(on surface: EditorSurface) {
        showCurrentLine(on: surface)
        showGuides(on: surface)
        ruler.isHidden = !surface.display[.ruler] || surface.rulerColumn == nil
        if let column = surface.rulerColumn {
            ruler.backgroundColor = surface.theme.guide
            ruler.frame = CGRect(x: x(ofColumn: column, on: surface), y: 0, width: 1, height: surface.size.height)
        }
    }

    private func x(ofColumn column: Int, on surface: EditorSurface) -> CGFloat {
        let x = surface.textLeft - surface.gutterWidth + CGFloat(column) * surface.font.cellWidth - surface.scrollX
        return (x * surface.scale).rounded() / surface.scale
    }

    private func showCurrentLine(on surface: EditorSurface) {
        let isShown = surface.display[.currentLine]
        let textPath = CGMutablePath()
        let gutterPath = CGMutablePath()
        let line = surface.document.lineOf(surface.textView.primarySelection().head)
        var lastTop: CGFloat?
        for fragment in surface.placed where isShown && fragment.info.line == line && fragment.rowTop != lastTop {
            let row = CGRect(x: 0, y: fragment.rowTop, width: surface.size.width, height: surface.font.rowHeight)
            textPath.addRect(row)
            gutterPath.addRect(row)
            lastTop = fragment.rowTop
        }
        currentLine.path = textPath
        currentNumber.path = gutterPath
        currentLine.fillColor = surface.theme.currentLine
        currentNumber.fillColor = surface.theme.currentLine
    }

    private func showGuides(on surface: EditorSurface) {
        let path = CGMutablePath()
        let columns = max(Int(surface.document.indentation().columns), 1)
        let isWrapped = surface.textView.isWrapped()
        for fragment in surface.placed where surface.display[.indentGuides] {
            // An unwrapped line can be in several pieces, side by side.
            guard fragment.info.startsLine || isWrapped else {
                continue
            }
            for level in 0..<Int(fragment.info.guides) {
                let x = x(ofColumn: level * columns, on: surface)
                // A wrapped row can start further left than its line does.
                let isClear = fragment.info.startsLine || x < fragment.x - surface.gutterWidth
                if isClear, x >= 0, x < surface.size.width {
                    path.addRect(CGRect(x: x, y: fragment.rowTop, width: 1, height: surface.font.rowHeight))
                }
            }
        }
        guides.path = path
        guides.fillColor = surface.theme.guide
    }
}
#endif
