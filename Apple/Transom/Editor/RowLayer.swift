#if os(macOS)
import CoreText
import QuartzCore
import TransomCore

/// One shaped piece of text, drawn once and then only moved.
nonisolated final class RowLayer: CALayer {
    /// Room above and below the row for accents and scripts taller than it.
    static let overhang: CGFloat = 4

    private(set) var line: CTLine?
    private var marks: InvisibleMarks?
    private var font: EditorFont?

    func show(_ line: CTLine, marks: InvisibleMarks? = nil, font: EditorFont, scale: CGFloat) {
        self.line = line
        self.marks = marks
        self.font = font
        let width = ceil(max(CTLineGetTypographicBounds(line, nil, nil, nil), marks?.width ?? 0)) + 4
        bounds = CGRect(x: 0, y: 0, width: width, height: font.rowHeight + 2 * Self.overhang)
        anchorPoint = .zero
        contentsScale = scale
        setNeedsDisplay()
    }

    func place(x: CGFloat, rowTop: CGFloat) {
        let target = CGPoint(x: x, y: rowTop - Self.overhang)
        if position != target {
            position = target
        }
    }

    override func draw(in context: CGContext) {
        guard let line, let font else { return }
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        let baseline = bounds.height - Self.overhang - font.baseline
        context.textPosition = CGPoint(x: 0, y: baseline)
        CTLineDraw(line, context)
        marks?.draw(in: context, baseline: baseline, font: font)
    }
}

/// Hands back layers that already show the wanted text, so scrolling and typing redraw only what's new.
struct RowLayerPool {
    private var previous: [UInt64: [RowLayer]] = [:]
    private var current: [UInt64: [RowLayer]] = [:]

    mutating func layer(for key: UInt64, in parent: CALayer, make: (RowLayer) -> Void) -> RowLayer {
        let layer: RowLayer
        if let reused = previous[key]?.popLast() {
            layer = reused
        } else {
            layer = RowLayer()
            layer.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
            make(layer)
            parent.addSublayer(layer)
        }
        current[key, default: []].append(layer)
        return layer
    }

    mutating func removeUnused() {
        for layer in previous.values.joined() {
            layer.removeFromSuperlayer()
        }
        previous = current
        current.removeAll(keepingCapacity: true)
    }

    mutating func removeAll() {
        for layer in previous.values.joined() {
            layer.removeFromSuperlayer()
        }
        previous.removeAll()
    }
}
#endif
