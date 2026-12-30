#if os(macOS)
import QuartzCore
import TransomCore

/// What's selected, the cursors, the pair of brackets by the cursor, and the text being composed.
final class SelectionMarks {
    let layer = CALayer()
    let carets = CALayer()
    private var marks: [CALayer] = []
    private var caretMarks: [CALayer] = []

    func show(on surface: EditorSurface) {
        let textView = surface.textView
        let theme = surface.theme
        var rects: [(CGRect, CGColor)] = []
        if surface.brackets.isFound {
            for place in [surface.brackets.first, surface.brackets.second] {
                let end = transom.ByteOffset(value: place.value + 1)
                rects += surface.rects(from: place, to: end).map { ($0, theme.bracket) }
            }
        }
        var caretRects: [CGRect] = []
        for index in 0..<textView.selectionCount() {
            let selection = textView.selection(index)
            let (start, end) = (min(selection.anchor, selection.head), max(selection.anchor, selection.head))
            rects += surface.rects(from: start, to: end).map { ($0, theme.selection) }
            if surface.showsCarets, let caret = surface.caretRect(at: selection.head) {
                caretRects.append(caret)
            }
        }
        if textView.hasMarkedText() {
            let marked = textView.markedRange()
            // The clause that's being converted has a thicker line, as elsewhere in macOS.
            let clause = textView.primarySelection()
            for (start, end, height) in [(marked.start, marked.end, 1.0), (clause.anchor, clause.head, 2.0)] {
                rects += surface.rects(from: start, to: end).map { rect in
                    (CGRect(x: rect.minX, y: rect.maxY - 1 - height, width: rect.width, height: height), theme.text)
                }
            }
        }
        for (index, (rect, color)) in rects.enumerated() {
            let mark = reuse(&marks, at: index, in: layer)
            mark.backgroundColor = color
            mark.frame = rect.offsetBy(dx: -surface.gutterWidth, dy: 0)
        }
        showCarets(caretRects.map { $0.offsetBy(dx: -surface.gutterWidth, dy: 0) }, color: theme.cursor)
        hide(marks, from: rects.count)
    }

    private func showCarets(_ rects: [CGRect], color: CGColor) {
        for (index, rect) in rects.enumerated() {
            let mark = reuse(&caretMarks, at: index, in: carets)
            mark.backgroundColor = color
            if mark.frame != rect || mark.animation(forKey: "blink") == nil {
                mark.frame = rect
                mark.add(blink, forKey: "blink")
            }
        }
        hide(caretMarks, from: rects.count)
    }

    /// Runs in the window server, so a blinking caret never wakes the app.
    private let blink: CAAnimation = {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [1, 1, 0, 0]
        animation.keyTimes = [0, 0.5, 0.6, 1]
        animation.duration = 1.1
        animation.repeatCount = .infinity
        return animation
    }()

    private func reuse(_ layers: inout [CALayer], at index: Int, in parent: CALayer) -> CALayer {
        if index == layers.count {
            let layer = CALayer()
            parent.addSublayer(layer)
            layers.append(layer)
        }
        layers[index].isHidden = false
        return layers[index]
    }

    private func hide(_ layers: [CALayer], from index: Int) {
        for layer in layers[index...] where !layer.isHidden {
            layer.isHidden = true
            layer.removeAllAnimations()
        }
    }
}
#endif
