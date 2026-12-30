#if os(macOS)
import QuartzCore
import TransomCore

/// Marks the lines in the gutter that aren't as they were in the last commit.
final class ChangeMarks {
    struct Placed {
        let change: transom.LineChange
        /// On screen, with some room around it for a click.
        var rect: CGRect
    }

    /// Their part of the gutter, beside the text.
    static let gutterWidth: CGFloat = 8

    let layer = CALayer()
    /// Whether the pointer is over the gutter, where wider marks are easier to click.
    var isPointedAt = false
    private(set) var placed: [Placed] = []
    private let added = CAShapeLayer()
    private let modified = CAShapeLayer()
    private let removed = CAShapeLayer()

    init() {
        for mark in [added, modified, removed] {
            layer.addSublayer(mark)
        }
    }

    func show(on surface: EditorSurface) {
        placed.removeAll(keepingCapacity: true)
        let addedPath = CGMutablePath()
        let modifiedPath = CGMutablePath()
        let removedPath = CGMutablePath()
        let count = surface.document.lineChangeCount()
        var lastTop: CGFloat?
        for fragment in surface.placed where count > 0 && fragment.rowTop != lastTop {
            lastTop = fragment.rowTop
            let line = fragment.info.line
            // What's changed in the lines that are folded into this one shows on it too.
            let hiddenEnd = fragment.info.isFolded ? surface.document.foldEnd(line).value.map { $0.value + 1 } : nil
            let end = max(hiddenEnd ?? 0, line.value + 1)
            var index = surface.document.firstLineChangeReaching(line)
            while index < count {
                let change = surface.document.lineChange(index)
                let marked = surface.document.markedLine(change)
                guard marked.value < end else {
                    break
                }
                index += 1
                if change.kind() == .Removed, marked == line {
                    // Past the last line when that has no newline, and otherwise in front of the one it's at.
                    let isBelow = marked.value < change.lines.first.value
                    if isBelow ? fragment.info.endsLine : fragment.info.startsLine {
                        let mark = arrow(at: fragment, isBelow: isBelow, on: surface)
                        removedPath.addPath(mark)
                        place(change, mark.boundingBox.insetBy(dx: -4, dy: -3))
                    }
                    continue
                }
                let row = strip(at: fragment, on: surface)
                (change.kind() == .Added ? addedPath : modifiedPath).addRect(row)
                place(change, CGRect(
                    x: surface.foldsRight, y: row.minY, width: Self.gutterWidth, height: row.height
                ))
            }
        }
        added.path = addedPath
        modified.path = modifiedPath
        removed.path = removedPath
        added.fillColor = surface.theme.added
        modified.fillColor = surface.theme.modified
        removed.fillColor = surface.theme.removed
    }

    private func strip(at fragment: EditorSurface.PlacedFragment, on surface: EditorSurface) -> CGRect {
        let width: CGFloat = isPointedAt ? 6 : 3
        return CGRect(
            x: surface.gutterWidth - 1 - width, y: fragment.rowTop, width: width, height: surface.font.rowHeight
        )
    }

    /// Points at the place between two lines that others were removed from.
    private func arrow(
        at fragment: EditorSurface.PlacedFragment, isBelow: Bool, on surface: EditorSurface
    ) -> CGPath {
        let half: CGFloat = isPointedAt ? 5 : 4
        // There's nothing above the first line for the upper half of it.
        let isFirst = fragment.info.line.value == 0 && !isBelow
        let y = fragment.rowTop + (isBelow ? surface.font.rowHeight : 0) + (isFirst ? half : 0)
        let left = surface.gutterWidth - 1 - half * 1.5
        let path = CGMutablePath()
        path.addLines(between: [
            CGPoint(x: left, y: y - half), CGPoint(x: surface.gutterWidth - 1, y: y), CGPoint(x: left, y: y + half),
        ])
        path.closeSubpath()
        return path
    }

    private func place(_ change: transom.LineChange, _ rect: CGRect) {
        if let last = placed.indices.last, placed[last].change == change {
            placed[last].rect = placed[last].rect.union(rect)
        } else {
            placed.append(Placed(change: change, rect: rect))
        }
    }

    func mark(at point: CGPoint) -> Placed? {
        // An arrow can reach over the strip of a line beside it, and is much smaller.
        placed.first { $0.change.kind() == .Removed && $0.rect.contains(point) }
            ?? placed.first { $0.rect.contains(point) }
    }

    func mark(of change: transom.LineChange) -> Placed? {
        placed.first { $0.change == change }
    }
}
#endif
