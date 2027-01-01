import AppKit
import Testing
@testable import Transom
import TransomCore

/// What's edited as its code in a Markdown preview, and footnotes, which show in another order than they're written in.
@MainActor
struct MarkdownWrittenTests {
    private func shown(_ markdown: String, at place: String? = nil, isBlockAsCode: Bool = false) -> String {
        let cursor = place.map { MarkdownScreen.offset(of: $0, in: markdown) } ?? 0
        return MarkdownScreen(markdown, cursor: cursor, isBlockAsCode: isBlockAsCode).text.string
            .replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    @Test func htmlShowsAsItsCodeWithTheCursorInIt() {
        // Arrange
        let markdown = "one\n\n<div>\n\n**two**\n\n</div>\n\nthree"

        // Assert
        #expect(shown(markdown) == "one\n**two**\nthree\n")
        #expect(shown(markdown, at: "two") == "one\n<div>\n\n**two**\n\n</div>\nthree\n")
        #expect(shown(markdown, at: "</div>") == shown(markdown, at: "two"))
    }

    @Test func whatDoesntShowHasALine() {
        // Arrange
        let markdown = "one\n\n[a]: b\n[c]: d\n\ntwo\n\n<!-- three -->\n\n- <a name=\"x\"></a>\n"

        // Assert
        #expect(shown(markdown) == "one\n 2 link addresses\ntwo\n Comment\n\t•\t- \n HTML\n"
            || shown(markdown).contains(" 2 link addresses\ntwo\n Comment\n"))
        #expect(shown(markdown).contains(" HTML\n"))
        #expect(shown(markdown, at: "d\n").hasPrefix("one\n[a]: b\n[c]: d\ntwo\n"))
        #expect(shown(markdown, at: "three").contains("two\n<!-- three -->\n"))
    }

    @Test func settingsShowTheirLinesWithTheCursorInThem() {
        // Arrange
        let markdown = "---\na: 1\n---\n\ntext"

        // Assert
        #expect(shown(markdown, at: "text") == "a: 1\ntext\n")
        #expect(shown(markdown, at: "1\n") == "---\na: 1\n---\ntext\n")
    }

    @Test func aBlockShowsAsItsCodeWhenThatsAskedFor() {
        // Arrange
        let markdown = "one\n\n| a |\n|---|\n| b |\n\ntwo"

        // Assert
        #expect(shown(markdown, at: "b |", isBlockAsCode: true) == "one\n| a |\n|---|\n| b |\ntwo\n")
        #expect(shown(markdown, at: "two", isBlockAsCode: true).hasSuffix("two\n"))
    }

    @Test func footnotesAreWhereTheyreWritten() {
        // Arrange
        let markdown = "one[^b]\n\n[^b]: note\n\n[^a]: first\n\n- two[^a]\n\nthree"

        for word in ["one", "note", "first", "two", "three"] {
            // Act
            let source = MarkdownScreen.offset(of: word, in: markdown)
            let screen = MarkdownScreen(markdown, cursor: source)
            let place = screen.parts.place(ofSource: source + 1, in: screen.string)

            // Assert
            #expect(screen.string.substring(from: place).hasPrefix(String(word.dropFirst())), "\(word)")
            #expect(screen.parts.source(at: place, in: screen.string) == source + 1, "\(word)")
        }
        let screen = MarkdownScreen(markdown)
        #expect(screen.string.range(of: "three").location < screen.string.range(of: "note").location)
    }

    @Test func theWayBackFromAFootnoteIsPartOfItsEnd() throws {
        // Arrange
        let markdown = "a[^b] c[^b] d[^e]\n\n[^b]: one\n\n[^e]: two"
        let screen = MarkdownScreen(markdown), end = MarkdownScreen.offset(of: "one", in: markdown) + 3
        let line = screen.string.paragraphRange(for: screen.string.range(of: "one"))

        for place in screen.string.range(of: "one").upperBound ..< NSMaxRange(line) {
            // Act
            let near = try #require(screen.parts.cursorPlace(near: place, isForward: true))

            // Assert
            #expect(screen.parts.source(at: near, in: screen.string) == end)
        }
        #expect(screen.parts.place(ofSource: end, in: screen.string) == screen.string.range(of: "one").upperBound)
    }

    @Test func typingInAFootnoteMovesWhatsBelowItInTheFile() throws {
        for (word, after) in [("note", "three"), ("first", "three"), ("one", "note"), ("three", "first")] {
            // Arrange
            let markdown = "one[^b]\n\n[^b]: note\n\n[^a]: first\n\n- two[^a]\n\nthree"
            let source = MarkdownScreen.offset(of: word, in: markdown) + 2
            var screen = MarkdownScreen(markdown, cursor: source)
            let typed = markdown.replacingOccurrences(of: word, with: "\(word.prefix(2))é\(word.dropFirst(2))")

            // Act
            let taken = screen.parts.take(source ..< source, with: "é", in: screen.string)
            let place = try #require(taken).place
            screen.text.replaceCharacters(in: place, with: "é")

            // Assert
            let whole = MarkdownScreen(typed, cursor: source)
            #expect(screen.text.string == whole.text.string, "\(word)")
            let other = MarkdownScreen.offset(of: after, in: typed)
            #expect(
                screen.parts.place(ofSource: other, in: screen.string)
                    == whole.parts.place(ofSource: other, in: whole.string), "\(word), \(after)"
            )
        }
    }

    @Test func everythingACursorIsInShows() {
        // Arrange
        let markdown = "```\na\n```\n\n<b>\nc\n</b>\n\n<!-- d -->"
        let ends = ["a\n", "c\n", "d"].map { MarkdownScreen.offset(of: $0, in: markdown) }

        // Act
        let screen = MarkdownScreen(markdown, cursor: ends[0], ends: ends)

        // Assert
        #expect(screen.text.string == "```\na\n```\n<b>\nc\n</b>\n<!-- d -->\n")
    }
}
