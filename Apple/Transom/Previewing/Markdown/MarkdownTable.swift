#if os(macOS)
import AppKit
import CoreText
import TransomCore

/// A table whose columns are as wide as what's in them, and share the room there is when it's less than that. AppKit's
/// own makes them all the same, and always as wide as the page.
///
/// It's made on another thread, and only used on the main one from then on.
nonisolated final class MarkdownTable: NSTextTable {
    private static let padding: CGFloat = 11
    private static let border: CGFloat = 1
    /// The most room that a word asks for. A longer one is broken.
    private static let widestWord: CGFloat = 160

    struct Widths: Equatable {
        /// The longest word's, and the longest line's.
        var least: CGFloat
        var most: CGFloat
    }

    private struct Cell {
        let box: NSTextTableBlock
        let column: Int
        let span: Int
        let text: Widths
        let images: [MarkdownImageAttachment]
    }

    private var cells: [Cell] = []
    private var fittedWidth: CGFloat = 0

    convenience init(columns: Int) {
        self.init()
        numberOfColumns = columns
        layoutAlgorithm = .automaticLayoutAlgorithm
        // AppKit ends the app when it joins the borders of a table that's inside a box, or next to one. Here, each cell
        // only has the borders that no other has.
        collapsesBorders = false
    }

    func makeBox(for cell: transom.PreviewBlock, look: MarkdownLook) -> NSTextTableBlock {
        let box = NSTextTableBlock(
            table: self, startingRow: Int(cell.row), rowSpan: Int(cell.rows), startingColumn: Int(cell.column),
            columnSpan: Int(cell.columns)
        )
        let edges: [NSRectEdge] = [.maxX, .maxY] + (cell.column == 0 ? [.minX] : []) + (cell.row == 0 ? [.minY] : [])
        for edge in edges {
            box.setWidth(Self.border, type: .absoluteValueType, for: .border, edge: edge)
        }
        box.setBorderColor(look.border)
        box.setWidth(6, type: .absoluteValueType, for: .padding)
        box.setWidth(Self.padding, type: .absoluteValueType, for: .padding, edge: .minX)
        box.setWidth(Self.padding, type: .absoluteValueType, for: .padding, edge: .maxX)
        box.verticalAlignment = .middleAlignment
        if cell.isHeader || (cell.row > 0 && cell.row.isMultiple(of: 2)) {
            box.backgroundColor = look.codeBackground
        }
        return box
    }

    /// Takes note of what a cell has in it, once that's there.
    func add(_ box: NSTextTableBlock, with text: NSAttributedString) {
        var images: [MarkdownImageAttachment] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            (value as? MarkdownImageAttachment).map { images.append($0) }
        }
        cells.append(Cell(
            box: box, column: box.startingColumn, span: box.columnSpan, text: Self.widths(of: text), images: images
        ))
    }

    /// The short marks count even while they're hidden, so that a column stays as it is when they show.
    private static func withoutLongMarks(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let longest = 4
        text.enumerateAttribute(
            .markdownHidden, in: NSRange(location: 0, length: text.length), options: .reverse
        ) { isHidden, range, _ in
            if isHidden != nil, range.length > longest {
                result.deleteCharacters(in: range)
            }
        }
        return result
    }

    private static func widths(of whole: NSAttributedString) -> Widths {
        let text = withoutLongMarks(whole)
        var widths = Widths(least: 0, most: 0)
        let string = text.string as NSString
        let all = NSRange(location: 0, length: string.length)
        string.enumerateSubstrings(in: all, options: .byLines) { _, range, _, _ in
            guard range.length > 0 else {
                return
            }
            let line = CTLineCreateWithAttributedString(text.attributedSubstring(from: range))
            // Lists and code in a cell start further in.
            let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            let indent = max(style?.headIndent ?? 0, CGFloat((style?.textBlocks.count ?? 1) - 1) * 24)
            let width = ceil(CTLineGetTypographicBounds(line, nil, nil, nil)) + indent + 1
            let words = string.substring(with: range).split(separator: " ").map(\.utf16.count)
            let longest = width * CGFloat(words.max() ?? 0) / CGFloat(range.length)
            widths.most = max(widths.most, width)
            widths.least = max(widths.least, min(longest * 1.15, widestWord, width))
        }
        return widths
    }

    // MARK: Fitting

    override func rect(
        for block: NSTextTableBlock, layoutAt point: NSPoint, in rect: NSRect, textContainer: NSTextContainer,
        characterRange: NSRange
    ) -> NSRect {
        fit(in: rect.width)
        return super.rect(
            for: block, layoutAt: point, in: rect, textContainer: textContainer, characterRange: characterRange
        )
    }

    /// Forgets what it was fitted to, when an image in it has another size.
    func refit() {
        fittedWidth = 0
    }

    private func fit(in room: CGFloat) {
        guard room != fittedWidth else {
            return
        }
        fittedWidth = room
        let around = 2 * Self.padding + Self.border
        var columns = Array(repeating: Widths(least: 0, most: 0), count: numberOfColumns)
        // Those in one column first, since the others only ask for what these leave out.
        for cell in cells.sorted(by: { $0.span < $1.span }) {
            let image = cell.images.map(\.naturalWidth).max() ?? 0
            let least = max(cell.text.least, min(image, Self.widestWord)), most = max(cell.text.most, image)
            let range = cell.column ..< min(cell.column + cell.span, columns.count)
            let gaps = around * CGFloat(range.count - 1)
            let missingLeast = least - gaps - columns[range].map(\.least).reduce(0, +)
            let missingMost = most - gaps - columns[range].map(\.most).reduce(0, +)
            for column in range {
                columns[column].least += max(missingLeast, 0) / CGFloat(range.count)
                columns[column].most += max(missingMost, 0) / CGFloat(range.count)
            }
        }
        // The last one's border is outside of what AppKit counts.
        let widths = Self.shared(columns, in: room - around * CGFloat(columns.count) - 2 * Self.border)
        for cell in cells {
            let range = cell.column ..< min(cell.column + cell.span, columns.count)
            let width = widths[range].reduce(0, +) + around * CGFloat(range.count - 1)
            cell.box.setContentWidth(max(width, 1), type: .absoluteValueType)
        }
    }

    /// Each column's width, as a browser would have it.
    static func shared(_ columns: [Widths], in room: CGFloat) -> [CGFloat] {
        let least = columns.map(\.least).reduce(0, +), most = columns.map(\.most).reduce(0, +)
        if most <= room {
            return columns.map { ceil($0.most) }
        }
        guard least < room else {
            return columns.map { floor($0.least * max(room, 0) / max(least, 1)) }
        }
        let share = (room - least) / max(most - least, 1)
        return columns.map { floor($0.least + ($0.most - $0.least) * share) }
    }
}
#endif
