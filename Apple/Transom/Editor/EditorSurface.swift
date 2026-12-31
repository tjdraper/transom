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
    private(set) var font: EditorFont { didSet { invalidateDrawing() } }
    var theme = Themes.shared.current(isDark: false) { didSet { if theme !== oldValue { invalidateDrawing() } } }
    var scale: CGFloat = 2 { didSet { if scale != oldValue { invalidateDrawing() } } }
    var size = CGSize.zero
    var showsCarets = true
    /// Whether what the search found is marked.
    var showsMatches = false
    var display = Settings.shared.display
    var isNewToGit = false
    /// Nil when there's nowhere to put it.
    var rulerColumn: Int?

    private(set) var topRow: Double = 0
    private(set) var scrollX: CGFloat = 0
    private(set) var placed: [PlacedFragment] = []
    private(set) var gutterWidth: CGFloat = 60
    private(set) var brackets = transom.BracketPair()

    private let textClip = CALayer()
    private let textContainer = CALayer()
    private let gutter = CALayer()
    private let gutterNumbers = CALayer()
    private var textPool = RowLayerPool()
    private var gutterPool = RowLayerPool()
    private let missingText = MissingText()
    private let backdrop = EditorBackdrop()
    private let matches = MatchMarks()
    private let selections = SelectionMarks()
    let folds = FoldMarks()
    let changes = ChangeMarks()

    init(document: transom.Document, textView: transom.DocumentView) {
        self.document = document
        self.textView = textView
        font = .current(tabColumns: Int(document.indentation().tabColumns))
        root.addSublayer(textClip)
        textClip.masksToBounds = true
        for layer in [backdrop.layer, matches.layer, selections.layer, textContainer, folds.layer, selections.carets] {
            textClip.addSublayer(layer)
        }
        root.addSublayer(gutter)
        gutter.masksToBounds = true
        for layer in [backdrop.gutterLayer, gutterNumbers, folds.gutterLayer, changes.layer] {
            gutter.addSublayer(layer)
        }
    }

    /// Where the arrows' part of the gutter ends, and the marks for changes start.
    var foldsRight: CGFloat { gutterWidth - ChangeMarks.gutterWidth }
    var textLeft: CGFloat { gutterWidth + 6 }
    var contentHeight: CGFloat { CGFloat(textView.rowCount()) * font.rowHeight }
    /// Wrapped lines leave nothing to scroll to.
    var contentWidth: CGFloat { textView.isWrapped() ? 0 : textLeft + textView.contentWidth() + 40 }

    /// Has everything drawn as the settings have it now.
    func displayChanged() {
        display = Settings.shared.display
        font = .current(tabColumns: font.tabColumns)
    }

    func updateMetrics() {
        let tabColumns = Int(document.indentation().tabColumns)
        if font.tabColumns != tabColumns {
            font = .current(tabColumns: tabColumns)
        }
        let digits = display[.lineNumbers] ? CGFloat(max(String(document.lines()).count, 2)) : 0
        gutterWidth = digits * font.cellWidth + (display[.lineNumbers] ? 12 : 0) + FoldMarks.gutterWidth
            + ChangeMarks.gutterWidth
        var metrics = transom.LayoutMetrics()
        metrics.cellWidth = font.cellWidth
        metrics.wideWidth = font.wideWidth
        metrics.tabColumns = Int32(font.tabColumns)
        if display[.wrapLines] {
            // The scroller lies over the text while it shows.
            let scroller = 16.0
            metrics.wrapWidth = max(size.width - textLeft - scroller, font.cellWidth * 10)
        }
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
        gutter.backgroundColor = theme.gutter
        gutter.frame = CGRect(x: 0, y: 0, width: gutterWidth, height: size.height)
        textClip.frame = CGRect(x: gutterWidth, y: 0, width: max(size.width - gutterWidth, 0), height: size.height)

        placeText()
        missingText.show(in: placed, of: textContainer, left: gutterWidth, font: font, color: theme.missing)
        layoutGutter()
        backdrop.show(on: self)
        folds.show(on: self)
        changes.show(on: self)
        matches.show(on: self)
        selections.show(on: self)
        return topRow
    }

    private func placeText() {
        let invisibles = InvisibleMarks.Finder(textView, shown: display.invisibles, lastLine: document.lines() - 1)
        placed.removeAll(keepingCapacity: true)
        for index in 0..<textView.fragmentCount() {
            let fragment = textView.fragment(index)
            let marked = invisibles.marked(in: fragment, at: index)
            let layer = textPool.layer(for: marked.key(with: fragment.key), in: textContainer) { layer in
                let line = shape(fragment)
                let marks = InvisibleMarks(marked, in: fragment, shapedAs: line, font: font, color: theme.invisible)
                layer.show(line, marks: marks, font: font, scale: scale)
            }
            let rowTop = pixelAligned((Double(fragment.row) - topRow) * font.rowHeight)
            let x = textLeft + fragment.x - scrollX
            layer.place(x: x - gutterWidth, rowTop: rowTop)
            if let line = layer.line {
                placed.append(PlacedFragment(index: index, info: fragment, line: line, rowTop: rowTop, x: x))
            }
        }
        textPool.removeUnused()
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
            let range = CFRange(location: Int(span.start), length: Int(span.length))
            let style = theme.style(span.style)
            CFAttributedStringSetAttribute(text, range, kCTForegroundColorAttributeName, style.color)
            if style.isBold || style.isItalic {
                let face = font.face(isBold: style.isBold, isItalic: style.isItalic)
                CFAttributedStringSetAttribute(text, range, kCTFontAttributeName, face)
            }
        }
        return CTLineCreateWithAttributedString(text)
    }

    /// The first line shown that isn't here yet.
    var firstMissingLine: transom.LineIndex? {
        placed.first { $0.info.isCut && $0.info.start == $0.info.end }?.info.line
    }

    // MARK: Gutter

    private func layoutGutter() {
        let currentLine = document.lineOf(textView.primarySelection().head)
        for fragment in placed where fragment.info.startsLine && display[.lineNumbers] {
            let line = fragment.info.line
            let isCurrent = line == currentLine
            let key = UInt64(line.value) << 1 | (isCurrent ? 1 : 0)
            let number = gutterPool.layer(for: key, in: gutterNumbers) { layer in
                let color = isCurrent ? theme.text : theme.lineNumber
                layer.show(font.shaped("\(line.value + 1)", color: color), font: font, scale: scale)
            }
            number.place(x: foldsRight - FoldMarks.gutterWidth + 4 - number.bounds.width, rowTop: fragment.rowTop)
        }
        gutterPool.removeUnused()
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
        return placed.compactMap { rect(from: start, to: end, in: $0) }
    }

    /// The part of a range that a fragment has, or nil when it has none.
    func rect(
        from start: transom.ByteOffset, to end: transom.ByteOffset, in fragment: PlacedFragment
    ) -> CGRect? {
        guard fragment.info.start < end, start <= fragment.info.end else { return nil }
        let from = max(start, fragment.info.start)
        // Past the line's end, the selection covers its newline too.
        let coversNewline = end > fragment.info.end && fragment.info.endsLine
        guard from < fragment.info.end || coversNewline else { return nil }
        let left = x(of: from, in: fragment)
        let right = x(of: min(end, fragment.info.end), in: fragment) + (coversNewline ? font.cellWidth : 0)
        return CGRect(x: left, y: fragment.rowTop, width: right - left, height: font.rowHeight)
    }

    /// The piece of text in the row a point is in.
    func fragment(inRowAt point: CGPoint) -> PlacedFragment? {
        let row = placed.filter { $0.rowTop <= point.y && point.y < $0.rowTop + font.rowHeight }
        return row.last { $0.x <= point.x } ?? row.first
    }

    func offset(at point: CGPoint) -> transom.ByteOffset {
        guard let first = placed.first, let last = placed.last else { return transom.ByteOffset() }
        if point.y < first.rowTop { return first.info.start }
        if point.y >= last.rowTop + font.rowHeight { return last.info.end }
        guard let fragment = fragment(inRowAt: point) else { return last.info.end }
        let position = CGPoint(x: point.x - fragment.x, y: 0)
        let unit = CTLineGetStringIndexForPosition(fragment.line, position)
        let offset = textView.offsetInFragment(fragment.index, Int32(max(unit, 0)))
        // Before the carriage return of a Windows line ending, and not after it.
        return min(offset, document.visibleEnd(fragment.info.line))
    }
}
#endif
