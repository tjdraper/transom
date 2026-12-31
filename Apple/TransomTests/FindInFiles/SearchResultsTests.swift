import Foundation
import Testing
@testable import Transom
import TransomCore
import TransomKit

struct SearchResultsTests {
    /// What a runner would find of a word in a text, with what each would become.
    private func found(_ word: String, in text: String, at path: String, becoming: String? = nil) -> FoundText {
        let bytes = Array(text.utf8)
        let wanted = Array(word.utf8)
        var matches: [TextMatch] = []
        var start = 0
        while start + wanted.count <= bytes.count {
            guard Array(bytes[start ..< start + wanted.count]) == wanted else {
                start += 1
                continue
            }
            let newLine = UInt8(ascii: "\n")
            let lineStart = (bytes[..<start].lastIndex(of: newLine) ?? -1) + 1
            let lineEnd = bytes[start...].firstIndex(of: newLine) ?? bytes.count
            matches.append(TextMatch(
                start: ByteOffset(start), end: ByteOffset(start + wanted.count),
                line: Int64(bytes[..<start].count { $0 == newLine }), lineStart: ByteOffset(lineStart),
                text: String(bytes: bytes[lineStart ..< lineEnd], encoding: .utf8) ?? "", replacement: becoming
            ))
            start += wanted.count
        }
        return FoundText(path: path, revision: "r_1", matches: matches)
    }

    private func results(_ found: FoundText..., leavingOut: SearchResults.LeftOut = []) -> SearchResults {
        let results = SearchResults(inProjectAt: "/shop", leavingOut: leavingOut)
        results.add(found)
        return results
    }

    private func matches(_ file: SearchedFile, in text: String) -> [String] {
        file.matches.map { DocumentText(text).string(from: $0.now.start, to: $0.now.end) }
    }

    // MARK: Listing

    @Test func filesAreInTheOrderOfTheirPaths() {
        // Act
        let results = results(
            found("a", in: "a\na", at: "/shop/src/file10"), found("a", in: "a", at: "/shop/src/file9"),
            found("a", in: "a", at: "/shop/app/z")
        )
        results.add([found("a", in: "a", at: "/shop/src/file9")])

        // Assert
        #expect(results.files.map(\.relativePath) == ["app/z", "src/file9", "src/file10"])
        #expect(results.files.map(\.matches.count) == [1, 2, 2], "a file can come in several parts")
        #expect(results.rows.count == 8)
    }

    @Test func twoWaysOfWritingALetterAreTwoFiles() {
        let results = results(
            found("a", in: "a", at: "/shop/\u{E9}"), found("a", in: "a", at: "/shop/e\u{301}")
        )
        #expect(results.files.count == 2)
    }

    @Test func goingOnFromTheLastMatchStartsOver() throws {
        // Arrange
        let results = results(found("a", in: "a a", at: "/shop/1"), found("a", in: "a", at: "/shop/2"))
        results.expand(results.files[1], false)

        // Act
        var seen: [ObjectIdentifier] = []
        var row = results.neighbor(of: nil, 1)
        for _ in 0 ..< 4 {
            seen.append(try #require(row).id)
            row = results.neighbor(of: row, 1)
        }

        // Assert
        let all = results.files.flatMap(\.matches).map { ObjectIdentifier($0) }
        #expect(seen == all + [all[0]])
        #expect(results.files[1].isExpanded, "a match that's folded away can be gone to")
        #expect(results.neighbor(of: .file(results.files[1]), -1)?.id == all[1])
        #expect(results.neighbor(of: nil, -1)?.id == all[2])
    }

    // MARK: Following the text

    @Test func matchesStayWithTheirTextAsItIsEdited() throws {
        // Arrange
        let text = "one total\ntwo total\ntotal three\n"
        let file = results(found("total", in: text, at: "/shop/a")).files[0]
        let edits = [
            [Change(start: 0, end: 0, text: "zéro\n")],
            [Change(start: 9, end: 9, text: "x"), Change(start: 15, end: 15, text: "y")],
            [Change(start: 0, end: 5, text: "")],
        ]

        // Act
        var now = text
        for changes in edits {
            now = try DocumentText(now).applying(changes).string
            file.follow(changes)
        }

        // Assert
        #expect(matches(file, in: now) == ["total", "total", "total"])
    }

    @Test func aMatchCoversWhatReplacesIt() throws {
        // Arrange
        let text = "total total"
        let file = results(found("total", in: text, at: "/shop/a")).files[0]
        let changes = [Change(start: 0, end: 5, text: "sum")]

        // Act
        file.follow(changes)

        // Assert
        #expect(matches(file, in: try DocumentText(text).applying(changes).string) == ["sum", "total"])
    }

    /// Edits anywhere, checked against marks kept in the text itself.
    @Test func matchesAreNeverLostToEditsBesideThem() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0 ..< 300 {
            // Arrange
            var text = "<ab>..<ab>\n<ab>.\n"
            let file = results(found("<ab>", in: text, at: "/shop/a")).files[0]
            for _ in 0 ..< 8 {
                let bytes = Array(text.utf8)
                // Never inside a match, where there's no right answer.
                let places = (0 ... bytes.count).filter { place in
                    !file.matches.contains { $0.now.start.bytes < place && place < $0.now.end.bytes }
                }
                let start = try #require(places.randomElement(using: &random))
                let end = start < bytes.count && bytes[start] != UInt8(ascii: "<") && Bool.random() ? start + 1 : start
                let typed = ["x", "é", "\n", "xy\n", ""].randomElement(using: &random) ?? ""
                let changes = [Change(start: ByteOffset(start), end: ByteOffset(end), text: typed)]
                guard (try? DocumentText(text).applying(changes)) != nil else {
                    continue
                }

                // Act
                text = try DocumentText(text).applying(changes).string
                file.follow(changes)
            }

            // Assert
            #expect(matches(file, in: text) == ["<ab>", "<ab>", "<ab>"], "in \(text)")
        }
    }

    // MARK: Finding a match in a text that changed unseen

    private func document(_ text: String) -> transom.Document {
        let document: transom.Document = transom.Document.create()
        document.showText(DocumentText(text).rope)
        return document
    }

    @Test func aMatchIsFoundWhereItsLineWent() throws {
        // Arrange
        let match = try #require(found("total", in: "a\n  total;\nb\n", at: "/shop/a").matches.first)

        // Act and assert
        #expect(document("a\n  total;\nb\n").finding(match) == match)
        let moved = document("new\nlines\na\n  total;\nb\n").finding(match)
        #expect(moved.line == 3 && moved.start == 14 && moved.end == 19)
        let nearest = document("  total;\n\n\n\nx\n  total;\n").finding(match)
        #expect(nearest.line == 0 && nearest.start == 2)
        let gone = document("a\nsum;\nb\n").finding(match)
        #expect(gone.line == 1 && gone.start == 2 && gone.end == 2 && gone.text == "sum;")
        let empty = document("").finding(match)
        #expect(empty.line == 0 && empty.start == 0 && empty.end == 0)
    }

    @Test func aLineIsReadAsItIsNow() throws {
        // Arrange
        let match = try #require(found("total", in: "a\ntotal\n", at: "/shop/a").matches.first)
        let long = String(repeating: "é", count: 1000)

        // Act
        let read = document("a\n\r\nmy total;\r\n").reading(TextMatch(
            start: 7, end: 12, line: 0, lineStart: 0, text: "", replacement: "sum"
        ))
        let cut = document(long + "total" + long).reading(TextMatch(
            start: 2000, end: 2005, line: 0, lineStart: 0, text: ""
        ))
        let past = document("a").reading(match)

        // Assert
        #expect(read.line == 2 && read.text == "my total;" && read.replacement == "sum")
        #expect(SearchLine(cut).found == "total" && cut.text.utf8.count <= 500)
        #expect(past.start <= 1 && past.text == "a")
    }

    // MARK: Replacing

    @Test func onlyChosenMatchesAreReplacedAndTheOthersCanFollow() throws {
        // Arrange. The second is replaced later, in the text the first made.
        let text = "total é total\r\ntotal\r\n"
        let results = results(found("total", in: text, at: "/shop/a", becoming: "a longer sum"))
        let file = results.files[0]
        file.matches[1].isChosen = false

        // Act
        let first = results.changes
        let after = try DocumentText(text).applying(first[0].changes).string
        results.replaced(first, as: ChangedTogether(files: [
            ChangedFile(path: "/shop/a", documentID: "doc_1", version: 2),
        ])) { _ in false }
        let left = matches(file, in: after)
        file.choose(true)
        let second = results.changes
        let last = try DocumentText(after).applying(second[0].changes).string

        // Assert
        #expect(first[0].revision == "r_1" && first[0].documentID == nil)
        #expect(Array(after.utf8) == Array("a longer sum é total\r\na longer sum\r\n".utf8))
        #expect(left == ["total"])
        #expect(second[0].documentID == "doc_1" && second[0].version == 2 && second[0].revision == nil)
        #expect(Array(last.utf8) == Array("a longer sum é a longer sum\r\na longer sum\r\n".utf8))
    }

    @Test func aFileWithNothingLeftGoes() {
        // Arrange
        let results = results(
            found("a", in: "a", at: "/shop/1", becoming: "b"), found("a", in: "a", at: "/shop/2", becoming: "b")
        )
        results.files[1].choose(false)
        #expect(results.chosen.matches == 1 && results.chosen.files == 1)

        // Act
        results.replaced(results.changes, as: ChangedTogether(files: [
            ChangedFile(path: "/shop/1", documentID: "doc_1", version: 2),
        ])) { _ in false }

        // Assert
        #expect(results.files.map(\.path) == ["/shop/2"])
        #expect(results.changes.isEmpty)
    }

    @Test func whatWasLeftOutStaysSoInANewSearch() {
        // Arrange. The second of two lines alike is left out.
        let before = results(found("a", in: "a;\na;\nab\n", at: "/shop/1", becoming: "b"))
        before.files[0].matches[1].isChosen = false

        // Act
        let after = results(
            found("a", in: "new\na;\na;\nab\n", at: "/shop/1", becoming: "b"), leavingOut: before.leavingOut
        )

        // Assert
        #expect(after.files[0].matches.map(\.isChosen) == [true, false, true])
        #expect(after.files[0].isChosen == nil)
    }

    // MARK: A line in the list

    @Test func aRowShowsWhatWouldTakeTheMatchsPlace() {
        // Arrange
        let match = TextMatch(
            start: 12, end: 18, line: 4, lineStart: 10, text: "\t $a\n", replacement: "x\ny"
        )

        // Act
        let line = SearchLine(match)

        // Assert
        #expect(line.number == 5 && line.before.isEmpty && line.found == "$a\n", "it's cut at the line's end")
        #expect(line.text(replacing: false, isEmphasized: false).string == "5  $a⏎")
        #expect(line.text(replacing: true, isEmphasized: false).string == "5  $a⏎x⏎y")
    }
}

struct SearchSettingsTests {
    @Test func patternsHaveCommasBetweenThem() throws {
        // Arrange
        var settings = SearchSettings()
        #expect(settings.search(in: "p_1") == nil)
        settings.text = "total"
        settings.included = "*.php, src/ ,,"
        settings.replacement = "sum"
        settings.options = [.regex, .ignored]

        // Act
        let search = try #require(settings.search(in: "p_1"))

        // Assert
        #expect(search.include == ["*.php", "src/"] && search.exclude.isEmpty)
        #expect(search.regex && search.includeIgnored && !search.matchCase && !search.wholeWords)
        #expect(search.replacement == nil, "it's only finding")
        settings.isReplacing = true
        #expect(settings.search(in: "p_1")?.replacement == "sum")
    }

    @Test func aFolderFromTheTreeMeansOnlyThatFolder() {
        // Arrange
        var settings = SearchSettings()

        // Act and assert
        settings.look(in: ["src", "app/[slug]", "src", "a,b"])
        #expect(settings.included == #"/src/, /app/\[slug]/, /a?b/"#)
        settings.look(in: ["src", ""])
        #expect(settings.included.isEmpty, "a file in the project's own folder means all of it")
    }

    @Test func selectedTextMeansItselfInAPattern() {
        // Arrange
        var settings = SearchSettings()

        // Act and assert
        settings.look(for: "a.b(")
        #expect(settings.text == "a.b(")
        settings.options = [.regex]
        settings.look(for: "a.b(")
        #expect(settings.text == "a\\.b\\(")
    }
}
