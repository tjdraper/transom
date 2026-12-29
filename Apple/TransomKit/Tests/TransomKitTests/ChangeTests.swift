import Testing
@testable import TransomKit

private struct ChangesFixture: Decodable {
    struct Case: Decodable {
        let name: String
        let text: String
        let steps: [[Change]]
        let result: String?
        let refused: Bool?
    }

    let cases: [Case]
}

/// The same texts every time.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

private struct RandomEdits {
    private static let letters = ["a", "é", "e\u{301}", "😀", "\r", "\n", "\u{FEFF}", ""]

    var generator = SeededGenerator(state: 1)

    mutating func number(below limit: Int) -> Int {
        Int.random(in: 0 ..< limit, using: &generator)
    }

    mutating func text(length: Int) -> String {
        (0 ..< length).map { _ in Self.letters[number(below: Self.letters.count)] }.joined()
    }

    mutating func changes(to text: String) -> [Change] {
        var boundaries = [0]
        for scalar in text.unicodeScalars {
            boundaries.append(boundaries[boundaries.count - 1] + scalar.utf8.count)
        }
        var changes: [Change] = []
        var index = number(below: boundaries.count)
        while index < boundaries.count {
            let end = min(index + number(below: 3), boundaries.count - 1)
            let replacement = self.text(length: number(below: 4))
            let change = Change(
                start: ByteOffset(boundaries[index]), end: ByteOffset(boundaries[end]), text: replacement
            )
            changes.append(change)
            index = end
            if number(below: 2) == 0 {
                break
            }
            index += number(below: 4)
        }
        return changes
    }
}

struct ChangeTests {
    @Test func passesTheSharedTable() throws {
        let fixture = try SharedFixtures.table("changes.json", as: ChangesFixture.self)

        #expect(!fixture.cases.isEmpty)
        for test in fixture.cases {
            var text = test.text
            var composed: [Change] = []
            let make = {
                for changes in test.steps {
                    text = try Change.apply(changes, to: text)
                    composed = Change.compose(composed, changes)
                }
            }
            if test.refused == true {
                #expect(throws: BadChanges.self, "\(test.name)") { try make() }
                continue
            }
            try make()
            let result = Array(try #require(test.result).utf8)
            #expect(Array(text.utf8) == result, "\(test.name)")
            let once = try Change.apply(composed, to: test.text)
            #expect(Array(once.utf8) == result, "\(test.name), joined into \(composed)")
        }
    }

    @Test func composingAndSplittingKeepTheText() throws {
        var random = RandomEdits()
        for _ in 0 ..< 50_000 {
            // Arrange
            let text = random.text(length: 12)
            let first = random.changes(to: text)
            let middle = try Change.apply(first, to: text)
            let next = random.changes(to: middle)
            let want = Array(try Change.apply(next, to: middle).utf8)

            // Act
            let composed = Change.compose(first, next)
            var split = text
            var rest = composed
            while !rest.isEmpty {
                let limit = ChangeSplitting.changeWeight + ChangeSplitting.byteWeight * (4 + random.number(below: 8))
                let cut = ChangeSplitting.split(rest, limit: limit)
                rest = cut.rest
                split = try Change.apply(cut.first, to: split)
            }

            // Assert
            let joined = Array(try Change.apply(composed, to: text).utf8)
            try #require(joined == want, "\(text.debugDescription) with \(first) then \(next)")
            try #require(Array(split.utf8) == want, "\(text.debugDescription) with \(composed), split")
        }
    }

    @Test func joiningWhatWasTypedInOrderKeepsTheText() throws {
        var random = RandomEdits()
        for _ in 0 ..< 20_000 {
            // Arrange
            let text = random.text(length: 12)
            var edited = text
            var typed: [Change] = []
            for _ in 0 ..< 6 {
                guard let change = random.changes(to: edited).first else {
                    continue
                }
                edited = try Change.apply([change], to: edited)
                typed.append(change)
            }

            // Act
            let joined = try Change.apply(Change.composeInOrder(typed), to: text)

            // Assert
            try #require(Array(joined.utf8) == Array(edited.utf8), "\(text.debugDescription) with \(typed)")
        }
    }

    @Test func manyChangesAreJoinedInOnePass() {
        // Arrange. A comment mark at the start of each of many lines, and then more indentation.
        let count = 50_000
        let marks = (0 ..< count).map { line in
            Change(start: ByteOffset(line * 13), end: ByteOffset(line * 13), text: "// ")
        }
        let spaces = (0 ..< count).map { line in
            Change(start: ByteOffset(line * 14), end: ByteOffset(line * 14), text: " ")
        }

        // Act
        let start = ContinuousClock.now
        let joined = Change.composeInOrder(marks + spaces)

        // Assert. One at a time, it would take minutes.
        #expect(joined.count == count)
        #expect(ContinuousClock.now - start < .seconds(5))
    }
}
