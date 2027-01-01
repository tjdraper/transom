import AppKit
import Testing
@testable import Transom
import TransomCore

/// What's edited as its code in a Markdown preview, and footnotes.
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
        #expect(screen.string.range(of: "three").location > screen.string.range(of: "note").location)
    }

    @Test func theStartOfALineIsNotTheLineAbove() throws {
        for (markdown, word) in [("a[^b]\n\n[^b]: one\n\nc", "one"), ("- a\n- two", "two")] {
            // Arrange
            let source = MarkdownScreen.offset(of: word, in: markdown)
            let screen = MarkdownScreen(markdown, cursor: source + 3)
            let end = screen.parts.place(ofSource: source + 3, in: screen.string)
            let line = screen.string.paragraphRange(for: NSRange(location: end, length: 0))

            // Act
            let start = try #require(screen.parts.arrowPlace(
                near: line.location, from: end, isForward: false, in: screen.string
            ))
            let above = try #require(screen.parts.arrowPlace(
                near: line.location, from: start, isForward: false, in: screen.string
            ))

            // Assert
            #expect(NSLocationInRange(start, line) && above < line.location, "\(word)")
        }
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
        let text = screen.string.range(of: "one").upperBound
        #expect(screen.parts.place(ofSource: end, in: screen.string) == text)
        let atEnd = screen.parts.arrowPlace(near: NSMaxRange(line) - 1, from: text, isForward: true, in: screen.string)
        #expect(atEnd == text)
        let next = try #require(screen.parts.arrowPlace(near: text + 1, from: text, isForward: true, in: screen.string))
        #expect(next >= NSMaxRange(line))
    }

    @Test func theArrowsGoThroughWhatRefersToAFootnote() throws {
        for markdown in ["a[^bc] d\n\n[^bc]: e", "[^bc]\n\n[^bc]: e"] {
            // Arrange
            let reference = MarkdownScreen.offset(of: "[^bc]", in: markdown)
            let screen = MarkdownScreen(markdown, cursor: reference)
            var place = screen.parts.place(ofSource: reference, in: screen.string)

            for source in reference + 1 ... reference + 5 {
                // Act
                place = try #require(screen.parts.arrowPlace(
                    near: place + 1, from: place, isForward: true, in: screen.string
                ))

                // Assert
                #expect(screen.parts.source(at: place, in: screen.string) == source, "\(markdown)")
            }
        }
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
