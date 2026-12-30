#if os(macOS)
import AppKit
import TransomCore

/// The comparison's rows and how high each is, for one width.
struct ComparisonLayout {
    private static let changeHeight: CGFloat = 30

    let rows: [ComparisonRows.Row]
    private(set) var heights: [CGFloat] = []
    let style: ComparisonStyle
    private let versions: ComparedVersions

    init(_ versions: ComparedVersions, around: [Int: Int64], font: EditorFont, theme: EditorTheme, width: CGFloat) {
        self.versions = versions
        let lineCount = versions.mine.shownLineCount
        style = ComparisonStyle(
            font: font, theme: theme, width: width, lastLine: max(lineCount, versions.theirs.shownLineCount)
        )
        rows = ComparisonRows(
            versions.changes.map { change in
                .init(
                    mine: change.mine.first.value ..< change.mine.end.value,
                    theirs: change.theirs.first.value ..< change.theirs.end.value
                )
            }, mineCount: lineCount, around: around
        ).rows
        heights = rows.map(height(of:))
    }

    private func height(of row: ComparisonRows.Row) -> CGFloat {
        guard case let .lines(mine, theirs, change) = row else {
            return Self.changeHeight
        }
        let own = mine.map { height(ofLine: $0, in: versions.mine) }
        // The same line is as high on both sides.
        let other = change == nil ? nil : theirs.map { height(ofLine: $0, in: versions.theirs) }
        return max(own ?? 0, other ?? 0)
    }

    private func height(ofLine line: Int64, in document: transom.Document) -> CGFloat {
        let index = transom.LineIndex(value: line)
        let bytes = CGFloat(document.visibleEnd(index).value - document.startOf(index).value)
        // Nothing takes more room than this for each of its bytes.
        let widest = max(style.font.cellWidth * CGFloat(style.font.tabColumns), style.font.wideWidth)
        if bytes * widest <= style.textWidth {
            return style.font.rowHeight
        }
        return style.height(of: ComparedLine(line, in: document, besides: nil, style: style, mark: nil).text)
    }

    /// The rows of a change, with the one above its lines.
    func rows(ofChange change: Int) -> ClosedRange<Int>? {
        rows.firstIndex(of: .change(change)).map { first in
            let lines = rows[first...].dropFirst().prefix { row in
                if case .lines(_, _, change) = row { true } else { false }
            }
            return first ... first + lines.count
        }
    }

    func view(ofMine mine: Int64?, theirs: Int64?, change: Int?, isCurrent: Bool) -> NSView {
        let isPair = change != nil && mine != nil && theirs != nil
        let own = isPair ? mine.map(versions.mine.lineString) : nil
        let other = isPair ? theirs.map(versions.theirs.lineString) : nil
        return ComparedLinesView(
            mine: mine.map {
                ComparedLine($0, in: versions.mine, besides: other, style: style, mark: style.mark(isTheirs: false))
            },
            theirs: theirs.map {
                ComparedLine($0, in: versions.theirs, besides: own, style: style, mark: style.mark(isTheirs: true))
            },
            style: style, choice: change.map { versions.choices[$0] }, isCurrent: isCurrent
        )
    }
}
#endif
