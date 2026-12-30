import Testing
@testable import Transom

struct ComparisonRowsTests {
    private static func described(_ rows: ComparisonRows) -> [String] {
        rows.rows.map { row in
            switch row {
            case let .change(index): "change \(index)"
            case let .lines(mine, theirs, _): "\(mine.map(String.init) ?? "-") \(theirs.map(String.init) ?? "-")"
            case let .hidden(count, gap): "hidden \(count) in \(gap)"
            case let .more(count, _): "more \(count)"
            }
        }
    }

    @Test func linesAreBesideEachOtherWithAFewAround() {
        let rows = ComparisonRows([
            .init(mine: 5 ..< 6, theirs: 5 ..< 8), .init(mine: 20 ..< 21, theirs: 22 ..< 22),
        ], mineCount: 30)
        #expect(Self.described(rows) == [
            "hidden 2 in 0", "2 2", "3 3", "4 4", "change 0", "5 5", "- 6", "- 7",
            "6 8", "7 9", "8 10", "hidden 8 in 1", "17 19", "18 20", "19 21", "change 1", "20 -",
            "21 22", "22 23", "23 24", "hidden 6 in 2",
        ])
    }

    @Test func nothingIsHiddenWhenAllOfItFits() {
        let rows = ComparisonRows([
            .init(mine: 1 ..< 2, theirs: 1 ..< 1), .init(mine: 6 ..< 7, theirs: 5 ..< 6),
        ], mineCount: 8)
        #expect(Self.described(rows) == [
            "0 0", "change 0", "1 -", "2 1", "3 2", "4 3", "5 4", "change 1", "6 5", "7 6",
        ])
    }

    @Test func moreAreShownWhenAsked() {
        let rows = ComparisonRows([.init(mine: 5 ..< 5, theirs: 5 ..< 6)], mineCount: 5, around: [0: 4])
        #expect(Self.described(rows) == ["hidden 1 in 0", "1 1", "2 2", "3 3", "4 4", "change 0", "- 5"])
    }

    @Test func aVeryLongChangeIsCut() {
        let most = ComparisonRows.mostOfAChange
        let rows = ComparisonRows([.init(mine: 0 ..< most + 7, theirs: 0 ..< 1)], mineCount: most + 7)
        #expect(Self.described(rows).last == "more 7")
    }
}
