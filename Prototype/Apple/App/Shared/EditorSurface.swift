import CoreText
import QuartzCore
import TransomCore

/// Draws the visible part of a document with Core Text into layers, for AppKit and UIKit alike.
/// Everything is placed relative to the viewport, since layers lose precision millions of points
/// into a long log.
final class EditorSurface {
    struct PlacedFragment {
        let index: Int32
        let info: transom.Fragment
        let line: CTLine
        let rowTop: CGFloat
        let x: CGFloat
    }

    let document: transom.Document
    let root = CALayer()
    var font: EditorFont { didSet { invalidateDrawing() } }
    var theme = EditorTheme(isDark: false) { didSet { if theme != oldValue { invalidateDrawing() } } }
    var scale: CGFloat = 2 { didSet { if scale != oldValue { invalidateDrawing() } } }
    var size = CGSize.zero
    var isWrapping = false
    var showsCarets = true
    /// UIKit draws its own caret and selection for the primary one.
    var drawsPrimarySelection = true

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
    private var markLayers: [CALayer] = []

    init(document: transom.Document, font: EditorFont) {
        self.document = document
        self.font = font
        root.addSublayer(textClip)
        textClip.masksToBounds = true
        for container in [selectionContainer, textContainer, caretContainer] {
            textClip.addSublayer(container)
        }
        root.addSublayer(gutter)
        gutter.masksToBounds = true
    }

    var drawnLayerCount: Int { textPool.drawnCount }
    var textLeft: CGFloat { gutterWidth + 6 }
    var contentHeight: CGFloat { CGFloat(document.rowCount()) * font.rowHeight }
    var contentWidth: CGFloat { isWrapping ? size.width : textLeft + document.contentWidth() + 40 }

    func updateMetrics() {
        let digits = max(String(document.lines()).count, 3)
        gutterWidth = CGFloat(digits) * font.cellWidth + 34
        var metrics = transom.LayoutMetrics()
        metrics.cellWidth = font.cellWidth
        metrics.wideWidth = font.wideWidth
        metrics.tabColumns = Int32(EditorFont.tabColumns)
        metrics.wrapWidth = isWrapping ? max(size.width - textLeft - 12, font.cellWidth * 10) : 0
        document.setLayoutMetrics(metrics)
    }

    /// Draws the viewport from `topRow`, and returns the top row it settled on.
    @discardableResult
    func layout(topRow requested: Double, scrollX: CGFloat) -> Double {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        self.scrollX = scrollX
        let left = scrollX - 50
        topRow = document.layoutViewport(requested, size.height / font.rowHeight, left, left + size.width + 100)

        root.backgroundColor = theme.background
        gutter.backgroundColor = theme.background
        gutter.frame = CGRect(x: 0, y: 0, width: gutterWidth, height: size.height)
        textClip.frame = CGRect(x: gutterWidth, y: 0, width: max(size.width - gutterWidth, 0), height: size.height)

        placed.removeAll(keepingCapacity: true)
        for index in 0..<document.fragmentCount() {
            let fragment = document.fragment(index)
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
        for span in UnsafeBufferPointer(start: fragment.spans, count: Int(fragment.spanCount)) {
            CFAttributedStringSetAttribute(
                text, CFRange(location: Int(span.start), length: Int(span.length)),
                kCTForegroundColorAttributeName, theme.color(for: span.style))
        }
        return CTLineCreateWithAttributedString(text)
    }

    // MARK: Gutter

    private func layoutGutter() {
        let currentLine = document.lineOf(document.primarySelection().head)
        var usedMarks = 0
        for fragment in placed where fragment.info.startsLine {
            let line = fragment.info.line
            let isCurrent = line == currentLine
            let key = UInt64(line.value) << 1 | (isCurrent ? 1 : 0)
            let number = gutterPool.layer(for: key, in: gutter) { layer in
                let color = isCurrent ? theme.text : theme.gray
                layer.show(label("\(line.value + 1)", color: color), font: font, scale: scale)
            }
            number.place(x: gutterWidth - 24 - number.bounds.width, rowTop: fragment.rowTop)
            if fragment.info.canFold {
                let isFolded = fragment.info.isFolded
                let chevron = gutterPool.layer(for: isFolded ? .max : .max - 1, in: gutter) { layer in
                    layer.show(label(isFolded ? "▸" : "▾", color: theme.gray), font: font, scale: scale)
                }
                chevron.place(x: gutterWidth - 18, rowTop: fragment.rowTop)
            }
            if fragment.info.mark != .None {
                let mark = reuse(&markLayers, at: usedMarks, in: gutter)
                usedMarks += 1
                mark.backgroundColor = fragment.info.mark == .Added ? theme.added : theme.modified
                mark.frame = CGRect(x: gutterWidth - 4, y: fragment.rowTop, width: 3, height: font.rowHeight)
            }
        }
        hide(markLayers, from: usedMarks)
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
        let primary = document.primarySelection()
        for index in 0..<document.selectionCount() {
            let selection = document.selection(index)
            let isPrimary = selection.head == primary.head && selection.anchor == primary.anchor
            if isPrimary && !drawsPrimarySelection { continue }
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
        if document.hasMarkedText() {
            let marked = document.markedRange()
            for rect in rects(from: marked.start, to: marked.end) {
                let layer = reuse(&selectionLayers, at: usedRects, in: selectionContainer)
                usedRects += 1
                layer.backgroundColor = theme.text
                layer.frame = CGRect(x: rect.minX - gutterWidth, y: rect.maxY - 2, width: rect.width, height: 1)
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
        let unit = document.utf16InFragment(fragment.index, offset)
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
        let offset = document.offsetInFragment(fragment.index, Int32(max(unit, 0)))
        let isWrappedEnd = offset == fragment.info.end && !fragment.info.endsLine && isWrapping
        return isWrappedEnd ? document.offsetInFragment(fragment.index, fragment.info.textLength - 1) : offset
    }

    func gutterLine(at point: CGPoint) -> transom.LineIndex? {
        guard point.x < gutterWidth else { return nil }
        return placed.last { $0.rowTop <= point.y && point.y < $0.rowTop + font.rowHeight }?.info.line
    }
}
