#if os(macOS)
/// What the comparison lists: each change's lines side by side, with a few around them that are the same.
struct ComparisonRows {
    enum Row: Equatable {
        case change(Int)
        /// Lines beside each other, by number. One side has none where the other has more.
        case lines(mine: Int64?, theirs: Int64?, change: Int?)
        /// Lines that are the same and aren't shown, which come before a change, or after the last one.
        case hidden(count: Int64, gap: Int)
        /// The rest of a change that's too long to list.
        case more(count: Int64, change: Int)
    }

    struct Change: Equatable {
        let mine: Range<Int64>
        let theirs: Range<Int64>
    }

    static let shownAround: Int64 = 3
    static let shownMore: Int64 = 20
    static let mostOfAChange: Int64 = 5000

    private(set) var rows: [Row] = []

    /// `mineCount` is how many lines the document has, and `around` how many to show by each gap's ends when
    /// it isn't the usual few.
    init(_ changes: [Change], mineCount: Int64, around: [Int: Int64] = [:]) {
        var end = (mine: Int64(0), theirs: Int64(0))
        for (index, change) in changes.enumerated() {
            addSame(end.mine ..< change.mine.lowerBound, theirsFrom: end.theirs, gap: index, around, isLast: false)
            rows.append(.change(index))
            add(change, index)
            end = (change.mine.upperBound, change.theirs.upperBound)
        }
        let last = max(mineCount, end.mine)
        addSame(end.mine ..< last, theirsFrom: end.theirs, gap: changes.count, around, isLast: true)
    }

    private mutating func add(_ change: Change, _ index: Int) {
        let count = Int64(max(change.mine.count, change.theirs.count))
        for line in 0 ..< min(count, Self.mostOfAChange) {
            rows.append(.lines(
                mine: line < change.mine.count ? change.mine.lowerBound + line : nil,
                theirs: line < change.theirs.count ? change.theirs.lowerBound + line : nil, change: index
            ))
        }
        if count > Self.mostOfAChange {
            rows.append(.more(count: count - Self.mostOfAChange, change: index))
        }
    }

    private mutating func addSame(
        _ lines: Range<Int64>, theirsFrom: Int64, gap: Int, _ around: [Int: Int64], isLast: Bool
    ) {
        let shown = around[gap] ?? Self.shownAround
        let atStart = gap == 0 ? 0 : min(shown, Int64(lines.count))
        let atEnd = isLast ? 0 : min(shown, Int64(lines.count) - atStart)
        let moved = theirsFrom - lines.lowerBound
        func add(_ some: Range<Int64>) {
            rows += some.map { .lines(mine: $0, theirs: $0 + moved, change: nil) }
        }
        add(lines.lowerBound ..< lines.lowerBound + atStart)
        let hidden = Int64(lines.count) - atStart - atEnd
        if hidden > 0 {
            rows.append(.hidden(count: hidden, gap: gap))
        }
        add(lines.upperBound - atEnd ..< lines.upperBound)
    }
}
#endif
