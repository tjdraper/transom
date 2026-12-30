#if os(macOS)
import CoreText
import QuartzCore
import TransomCore

/// Draws the visible part of a document with Core Text into layers, so scrolling
/// and typing only shape what's new. Everything is placed relative to the viewport, since layers lose
/// precision millions of points into a long log.
final class EditorSurface {
    struct PlacedFragment {
        let index: Int32
        let info: transom.Fragment
        let line: CTLine
        let rowTop: CGFloat
        let x: CGFloat
    }

    let document: transom.Document
    let textView: transom.DocumentView
    let root = CALayer()
    var font: EditorFont { didSet { invalidateDrawing() } }
    var theme = EditorTheme(isDark: false) { didSet { if theme != oldValue { invalidateDrawing() } } }
    var scale: CGFloat = 2 { didSet { if scale != oldValue { invalidateDrawing() } } }
    var size = CGSize.zero
    var showsCarets = true

    private(set) var topRow: Double = 0
    private(set) var scrollX: CGFloat = 0
    private(set) var placed: [PlacedFragment] = []
    private(set) var gutterWidth: CGFloat = 60

    private let textClip = CALayer()
    private let selectionContainer = CALayer()
    private let textContainer = CALayer()
    private let caretContainer = CALayer()
    private let gutter = CALayer()
    private var textPool = RowLayerPool()
    private var gutterPool = RowLayerPool()
    private var selectionLayers: [CALayer] = []
    private var caretLayers: [CALayer] = []
    private let missingText = MissingText()
    private var brackets = transom.BracketPair()

    init(document: transom.Document, textView: transom.DocumentView, font: EditorFont) {
        self.document = document
        self.textView = textView
        self.font = font
        root.addSublayer(textClip)
        textClip.masksToBounds = true
        for container in [selectionContainer, textContainer, caretContainer] {
            textClip.addSublayer(container)
        }
        root.addSublayer(gutter)
        gutter.masksToBounds = true
    }

    var textLeft: CGFloat { gutterWidth + 6 }
    var contentHeight: CGFloat { CGFloat(textView.rowCount()) * font.rowHeight }
    var contentWidth: CGFloat { textLeft + textView.contentWidth() + 40 }

    func updateMetrics() {
        let tabColumns = Int(document.indentation().tabColumns)
        if font.tabColumns != tabColumns {
            font = EditorFont(size: font.size, tabColumns: tabColumns)
        }
        let digits = max(String(document.lines()).count, 3)
        gutterWidth = CGFloat(digits) * font.cellWidth + 26
        var metrics = transom.LayoutMetrics()
        metrics.cellWidth = font.cellWidth
        metrics.wideWidth = font.wideWidth
        metrics.tabColumns = Int32(font.tabColumns)
        textView.setLayoutMetrics(metrics)
    }

    /// Looks for the bracket that belongs with the one by the cursor. That can take longer than drawing, so
    /// scrolling goes on with what was found.
    func updateBrackets() {
        brackets = showsCarets && textView.selectionCount() == 1 ? textView.bracketsAtCursor() : transom.BracketPair()
    }

    /// The place in the text's rows that a point is in, also past the end of a line.
    func rowPosition(at point: CGPoint) -> transom.RowPosition {
        let row = Int64((topRow + Double(point.y / font.rowHeight)).rounded(.down))
        return transom.RowPosition(row: row, x: Double(max(point.x - textLeft + scrollX, 0)))
    }

    /// Draws the viewport from `topRow`, and returns the top row it settled on.
    @discardableResult
    func layout(topRow requested: Double, scrollX: CGFloat) -> Double {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        self.scrollX = scrollX
        let left = scrollX - 50
        topRow = textView.layoutViewport(requested, size.height / font.rowHeight, left, left + size.width + 100)

        root.backgroundColor = theme.background
        gutter.backgroundColor = theme.background
        gutter.frame = CGRect(x: 0, y: 0, width: gutterWidth, height: size.height)
        textClip.frame = CGRect(x: gutterWidth, y: 0, width: max(size.width - gutterWidth, 0), height: size.height)

        placed.removeAll(keepingCapacity: true)
        for index in 0..<textView.fragmentCount() {
            let fragment = textView.fragment(index)
            let layer = textPool.layer(for: fragment.key, in: textContainer) { layer in
                layer.show(shape(fragment), font: font, scale: scale)
            }
            let rowTop = pixelAligned((Double(fragment.row) - topRow) * font.rowHeight)
            let x = textLeft + fragment.x - scrollX
            layer.place(x: x - gutterWidth, rowTop: rowTop)
            if let line = layer.line {
                placed.append(PlacedFragment(index: index, info: fragment, line: line, rowTop: rowTop, x: x))
            }
        }
        textPool.removeUnused()
        missingText.show(in: placed, of: textContainer, left: gutterWidth, font: font, color: theme.missing)
        layoutGutter()
        layoutSelections()
        return topRow
    }

    func invalidateDrawing() {
        textPool.removeAll()
        gutterPool.removeAll()
    }

    // Positions between pixels blur the text while it scrolls.
    private func pixelAligned(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }

    private func shape(_ fragment: transom.Fragment) -> CTLine {
        let string = CFStringCreateWithCharacters(nil, fragment.text, Int(fragment.textLength))
        let attributes = [
            kCTFontAttributeName: font.font,
            kCTForegroundColorAttributeName: theme.text,
            kCTParagraphStyleAttributeName: font.paragraphStyle,
        ] as CFDictionary
        guard let text = CFAttributedStringCreateMutable(nil, 0) else { fatalError("Out of memory") }
        CFAttributedStringReplaceString(text, CFRange(), string)
        CFAttributedStringSetAttributes(text, CFRange(location: 0, length: Int(fragment.textLength)), attributes, true)
        for span in UnsafeBufferPointer(start: fragment.styles, count: Int(fragment.styleCount)) {
            CFAttributedStringSetAttribute(
                text, CFRange(location: Int(span.start), length: Int(span.length)),
                kCTForegroundColorAttributeName, theme.color(for: span.style)
            )
        }
        return CTLineCreateWithAttributedString(text)
    }

    // MARK: Text that hasn't arrived

    /// The first line shown that isn't here yet.
    var firstMissingLine: transom.LineIndex? {
        placed.first { $0.info.isCut && $0.info.start == $0.info.end }?.info.line
    }

    // MARK: Gutter

    private func layoutGutter() {
        let currentLine = document.lineOf(textView.primarySelection().head)
        for fragment in placed where fragment.info.startsLine {
            let line = fragment.info.line
            let isCurrent = line == currentLine
            let key = UInt64(line.value) << 1 | (isCurrent ? 1 : 0)
            let number = gutterPool.layer(for: key, in: gutter) { layer in
                let color = isCurrent ? theme.text : theme.gray
                layer.show(label("\(line.value + 1)", color: color), font: font, scale: scale)
            }
            number.place(x: gutterWidth - 14 - number.bounds.width, rowTop: fragment.rowTop)
        }
        gutterPool.removeUnused()
    }

    private func label(_ string: String, color: CGColor) -> CTLine {
        let attributes = [kCTFontAttributeName: font.font, kCTForegroundColorAttributeName: color] as CFDictionary
        return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, string as CFString, attributes))
    }

    // MARK: Selections and carets

    private func layoutSelections() {
        var usedRects = 0
        var usedCarets = 0
        if brackets.isFound {
            for place in [brackets.first, brackets.second] {
                for rect in rects(from: place, to: transom.ByteOffset(value: place.value + 1)) {
                    let layer = reuse(&selectionLayers, at: usedRects, in: selectionContainer)
                    usedRects += 1
                    layer.backgroundColor = theme.bracket
                    layer.frame = rect.offsetBy(dx: -gutterWidth, dy: 0)
                }
            }
        }
        for index in 0..<textView.selectionCount() {
            let selection = textView.selection(index)
            for rect in rects(from: min(selection.anchor, selection.head), to: max(selection.anchor, selection.head)) {
                let layer = reuse(&selectionLayers, at: usedRects, in: selectionContainer)
                usedRects += 1
                layer.backgroundColor = theme.selection
                layer.frame = rect.offsetBy(dx: -gutterWidth, dy: 0)
            }
            if showsCarets, let caret = caretRect(at: selection.head) {
                let layer = reuse(&caretLayers, at: usedCarets, in: caretContainer)
                usedCarets += 1
                layer.backgroundColor = theme.cursor
                let frame = caret.offsetBy(dx: -gutterWidth, dy: 0)
                if layer.frame != frame || layer.animation(forKey: "blink") == nil {
                    layer.frame = frame
                    layer.add(blink, forKey: "blink")
                }
            }
        }
        if textView.hasMarkedText() {
            let marked = textView.markedRange()
            // The clause that's being converted has a thicker line, as elsewhere in macOS.
            let clause = textView.primarySelection()
            let lines = [(marked.start, marked.end, 1.0), (clause.anchor, clause.head, 2.0)]
            for (start, end, height) in lines {
                for rect in rects(from: start, to: end) {
                    let layer = reuse(&selectionLayers, at: usedRects, in: selectionContainer)
                    usedRects += 1
                    layer.backgroundColor = theme.text
                    layer.frame = CGRect(
                        x: rect.minX - gutterWidth, y: rect.maxY - 1 - height, width: rect.width, height: height
                    )
                }
            }
        }
        hide(selectionLayers, from: usedRects)
        hide(caretLayers, from: usedCarets)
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

    // MARK: Geometry, in the viewport's coordinates

    private func x(of offset: transom.ByteOffset, in fragment: PlacedFragment) -> CGFloat {
        let unit = textView.utf16InFragment(fragment.index, offset)
        return fragment.x + CTLineGetOffsetForStringIndex(fragment.line, CFIndex(unit), nil)
    }

    func caretRect(at offset: transom.ByteOffset) -> CGRect? {
        for fragment in placed where fragment.info.start <= offset {
            let isInside = offset < fragment.info.end || (offset == fragment.info.end && fragment.info.endsLine)
            if isInside {
                return CGRect(x: x(of: offset, in: fragment) - 1, y: fragment.rowTop, width: 2, height: font.rowHeight)
            }
        }
        return nil
    }

    func rects(from start: transom.ByteOffset, to end: transom.ByteOffset) -> [CGRect] {
        guard start < end else { return [] }
        return placed.compactMap { fragment in
            guard fragment.info.start < end, start <= fragment.info.end else { return nil }
            let from = max(start, fragment.info.start)
            let left = x(of: from, in: fragment)
            // Past the line's end, the selection covers its newline too.
            let coversNewline = end > fragment.info.end && fragment.info.endsLine
            guard from < fragment.info.end || coversNewline else { return nil }
            let right = x(of: min(end, fragment.info.end), in: fragment) + (coversNewline ? font.cellWidth : 0)
            return CGRect(x: left, y: fragment.rowTop, width: right - left, height: font.rowHeight)
        }
    }

    func offset(at point: CGPoint) -> transom.ByteOffset {
        guard let first = placed.first, let last = placed.last else { return transom.ByteOffset() }
        if point.y < first.rowTop { return first.info.start }
        if point.y >= last.rowTop + font.rowHeight { return last.info.end }
        let row = placed.filter { $0.rowTop <= point.y && point.y < $0.rowTop + font.rowHeight }
        guard let fragment = row.last(where: { $0.x <= point.x }) ?? row.first else { return last.info.end }
        let position = CGPoint(x: point.x - fragment.x, y: 0)
        let unit = CTLineGetStringIndexForPosition(fragment.line, position)
        let offset = textView.offsetInFragment(fragment.index, Int32(max(unit, 0)))
        // Before the carriage return of a Windows line ending, and not after it.
        return min(offset, document.visibleEnd(fragment.info.line))
    }
}
#endif
