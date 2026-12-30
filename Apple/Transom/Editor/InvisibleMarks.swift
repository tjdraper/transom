#if os(macOS)
import CoreText
import TransomCore

/// The tabs, spaces, and returns shown in one piece of a line, drawn with its text.
nonisolated struct InvisibleMarks {
    /// Which of a piece's characters to show, in UTF-16 units, and whether its return is one.
    struct Marked: Hashable {
        var units: [Range<Int>] = []
        var hasReturn = false

        /// Tells a drawing with these marks from one of the same text without them.
        func key(with text: UInt64) -> UInt64 {
            guard !units.isEmpty || hasReturn else {
                return text
            }
            return text ^ UInt64(bitPattern: Int64(hashValue))
        }
    }

    private var spaces: [CGFloat] = []
    private var tabs: [ClosedRange<CGFloat>] = []
    private var ending: (CTLine, CGFloat)?
    private let color: CGColor

    init(
        _ marked: Marked, in fragment: transom.Fragment, shapedAs line: CTLine, font: EditorFont, color: CGColor
    ) {
        self.color = color
        let text = UnsafeBufferPointer(start: fragment.text, count: Int(fragment.textLength))
        func x(_ unit: Int) -> CGFloat { CTLineGetOffsetForStringIndex(line, unit, nil) }
        for unit in marked.units.joined() {
            if text[unit] == 0x20 {
                spaces.append(x(unit) + font.cellWidth / 2)
            } else if text[unit] == 0x9 {
                let start = x(unit)
                tabs.append(start ... max(x(unit + 1), start))
            }
        }
        if marked.hasReturn {
            ending = (font.shaped("¬", color: color), CTLineGetTypographicBounds(line, nil, nil, nil))
        }
    }

    var width: CGFloat {
        ending.map { $0.1 + CTLineGetTypographicBounds($0.0, nil, nil, nil) } ?? 0
    }

    /// Draws them around the text's baseline, with up being up.
    func draw(in context: CGContext, baseline: CGFloat, font: EditorFont) {
        let middle = baseline + CTFontGetXHeight(font.font) / 2
        context.setFillColor(color)
        for x in spaces {
            context.fillEllipse(in: CGRect(x: x - 0.9, y: middle - 0.9, width: 1.8, height: 1.8))
        }
        context.setStrokeColor(color)
        context.setLineWidth(1)
        for tab in tabs where tab.upperBound - tab.lowerBound > 5 {
            let end = tab.upperBound - 2
            context.move(to: CGPoint(x: tab.lowerBound + 2, y: middle))
            context.addLine(to: CGPoint(x: end, y: middle))
            context.move(to: CGPoint(x: end - 3, y: middle + 3))
            context.addLine(to: CGPoint(x: end, y: middle))
            context.addLine(to: CGPoint(x: end - 3, y: middle - 3))
        }
        context.strokePath()
        if let (line, x) = ending {
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, context)
        }
    }
}

extension InvisibleMarks {
    /// Finds what to show in each piece of text on screen.
    struct Finder {
        private let textView: transom.DocumentView
        private let shown: DisplaySettings.Invisibles
        private let lastLine: Int64
        private let selections: [(start: transom.ByteOffset, end: transom.ByteOffset)]

        init(_ textView: transom.DocumentView, shown: DisplaySettings.Invisibles, lastLine: Int64) {
            self.textView = textView
            self.shown = shown
            self.lastLine = lastLine
            selections = shown != .selection ? [] : (0..<textView.selectionCount()).compactMap { index in
                let span = textView.selection(index)
                return span.anchor == span.head ? nil : (min(span.anchor, span.head), max(span.anchor, span.head))
            }
        }

        func marked(in fragment: transom.Fragment, at index: Int32) -> Marked {
            let endsWithReturn = fragment.endsLine && fragment.line.value < lastLine
            switch shown {
            case .never:
                return Marked()
            case .always:
                return Marked(units: [0..<Int(fragment.textLength)], hasReturn: endsWithReturn)
            case .selection:
                var marked = Marked()
                for (start, end) in selections where start <= fragment.end && end > fragment.start {
                    let first = Int(textView.utf16InFragment(index, max(start, fragment.start)))
                    let last = Int(textView.utf16InFragment(index, min(end, fragment.end)))
                    if first < last {
                        marked.units.append(first..<last)
                    }
                    marked.hasReturn = marked.hasReturn || (endsWithReturn && end > fragment.end)
                }
                return marked
            }
        }
    }
}
#endif
