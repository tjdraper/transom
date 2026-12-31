import AppKit
import Testing
@testable import Transom
import TransomCore
import TransomKit

@MainActor
struct MarkdownEditingTests {
    private let look = MarkdownLook(for: NSView(), tabColumns: 4, isEditing: true)

    private static let sample = """
    # Títle with *stars*

    Some **bold 日本** text, `code`, [a link](https://example.com) and \\*.
    More of it\\
    and 🎉 more.

    > quoted
    > **twice**

    - one
    - [ ] two

    | **a** |  |
    |---|---|
    | b | c |

    ```swift
    let a = 1
    ```


    End
    """

    private struct Screen {
        var parts = MarkdownParts()
        let text = NSMutableAttributedString()
        var string: NSString { text.string as NSString }
    }

    private func screen(_ markdown: String, cursor: Int = 0) -> Screen {
        var screen = Screen()
        let update = MarkdownReading.readNow(.init(
            text: DocumentText(markdown), look: look, toggled: [], shown: nil, isAllNew: false, cursor: cursor
        ))
        update.parts.forEach { screen.text.append($0.text) }
        _ = screen.parts.replace(update.replaced, with: update.parts, sources: update.sources)
        return screen
    }

    @Test func everyPlaceTheCursorCanBeIsAPlaceInTheFile() throws {
        // Arrange
        let screen = screen(Self.sample)
        let bytes = Array(Self.sample.utf8)

        for place in 0 ..< screen.string.length where !UTF16.isTrailSurrogate(screen.string.character(at: place)) {
            // Act
            let source = try #require(screen.parts.source(at: place, in: screen.string))
            let shown = screen.parts.place(ofSource: source, in: screen.string)

            // Assert
            #expect(screen.parts.source(at: shown, in: screen.string) == source, "\(place)")
            #expect(source == bytes.count || bytes[source] & 0xC0 != 0x80, "between characters, at \(place)")
        }
    }

    /// How many bytes come before some text.
    private func offset(of text: String, in markdown: String) throws -> Int {
        let start = try #require(markdown.range(of: text)).lowerBound
        return markdown.utf8.distance(from: markdown.startIndex, to: start)
    }

    @Test func aBlocksFencesShowWithTheCursorInIt() throws {
        // Arrange
        let markdown = "one\n\n> ```swift\n> let a = 1\n> ```\n\ntwo"

        // Act
        let hidden = screen(markdown)
        let atCode = screen(markdown, cursor: try offset(of: "a = 1", in: markdown))
        let atFence = screen(markdown, cursor: try offset(of: "\n\ntwo", in: markdown))

        // Assert
        #expect(hidden.text.string == "one\nlet a = 1\ntwo\n")
        #expect(atCode.text.string == "one\n```swift\nlet a = 1\n```\ntwo\n")
        #expect(atFence.text.string == atCode.text.string)
    }

    @Test func anImagesCodeShowsBelowIt() throws {
        // Arrange
        let alone = "one\n\n![a](b.png)\n\ntwo", inside = "one ![a](b.png) two [![c](d)](e)"

        // Act
        let hidden = screen(alone)
        let shown = screen(alone, cursor: try offset(of: "b.png", in: alone))
        let between = screen(inside, cursor: try offset(of: "b.png", in: inside))

        // Assert
        #expect(hidden.text.string == "one\n\u{FFFC}\ntwo\n")
        #expect(shown.text.string == "one\n\u{FFFC}\u{2028}![a](b.png)\ntwo\n")
        #expect(between.text.string == "one \u{FFFC}\u{2028}![a](b.png)\u{2028} two [\u{FFFC}](e)\n")
    }

    @Test func theArrowsGoThroughWhatAnImageIsWrittenWith() throws {
        for markdown in ["one\n\n![a](b)\n\ntwo", "one ![a](b) two", "![a](b)![c](d)", "- ![a](b)"] {
            // Arrange
            let image = try offset(of: "![a](b)", in: markdown)
            let screen = screen(markdown, cursor: image + 2)
            for isForward in [true, false] {
                var place = screen.parts.place(ofSource: isForward ? image : image + 7, in: screen.string)
                var sources = [isForward ? image : image + 7]

                // Act
                while isForward ? sources.last ?? 0 < image + 7 : sources.last ?? 0 > image {
                    let step = isForward ? place + 1 : place - 1
                    let next = try #require(screen.parts.arrowPlace(
                        near: step, from: place, isForward: isForward, in: screen.string
                    ))
                    let source = try #require(screen.parts.source(at: next, in: screen.string))
                    try #require(source != sources.last, "stuck at \(source) in \(markdown)")
                    sources.append(source)
                    place = screen.parts.place(ofSource: source, in: screen.string)
                }

                // Assert
                let all = Array(image ... image + 7)
                #expect(sources == (isForward ? all : all.reversed()), "\(markdown)")
            }
        }
    }

    @Test func theArrowsReachEveryPlace() throws {
        // Arrange
        let screen = screen(Self.sample + "\n\n---\n\n- [x] a\n  1. b\n\n| a |\n|---|\n\n| b |\n|---|\n\nLast")
        let last = screen.string.range(of: "Last")

        for isForward in [true, false] {
            // Act
            var place = isForward ? 0 : NSMaxRange(last)
            var sources = Set<Int>()
            while isForward ? place < NSMaxRange(last) : place > 0 {
                // As far as AppKit goes, which is over a whole character.
                let character = screen.string.rangeOfComposedCharacterSequence(at: isForward ? place : place - 1)
                let step = isForward ? NSMaxRange(character) : character.location
                let next = try #require(screen.parts.arrowPlace(
                    near: step, from: place, isForward: isForward, in: screen.string
                ))
                let source = try #require(screen.parts.source(at: next, in: screen.string))
                let shown = screen.parts.place(ofSource: source, in: screen.string)

                // Assert
                try #require(isForward ? shown > place : shown < place, "stuck at \(place)")
                sources.insert(source)
                place = shown
            }
            #expect(sources.contains(Self.sample.utf8.distance(
                from: Self.sample.startIndex, to: Self.sample.range(of: "- one")?.lowerBound ?? Self.sample.startIndex
            )))
            #expect(sources.count > Self.sample.utf16.count * 3 / 4)
        }
    }

    @Test func whatIsTypedIsShownAsReadingItWould() throws {
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 300 {
            // Arrange
            var screen = screen(Self.sample)
            let typed = ["x", "é", "日", "🎉"].randomElement(using: &generator) ?? "x"
            let words = ["Títle", "Some", "bold", "text", "code", "link", "More", "quoted", "two", "End"]
            let word = Self.sample.range(of: words.randomElement(using: &generator) ?? "End")
            let index = Self.sample.index(after: try #require(word).lowerBound)
            let source = Self.sample.utf8.distance(from: Self.sample.startIndex, to: index)
            var markdown = Self.sample
            markdown.insert(contentsOf: typed, at: index)

            // Act
            let taken = screen.parts.take(source ..< source, with: typed, in: screen.string)
            screen.text.replaceCharacters(in: try #require(taken).place, with: typed)

            // Assert
            let whole = self.screen(markdown)
            #expect(screen.text.string == whole.text.string)
            #expect(screen.parts.places == whole.parts.places && screen.parts.sources == whole.parts.sources)
            let pieces = screen.parts.parts.flatMap(\.pieces), expected = whole.parts.parts.flatMap(\.pieces)
            #expect(
                pieces.map(\.source) == expected.map(\.source) && pieces.map(\.span) == expected.map(\.span),
                "\(typed) in \(word.map { Self.sample[$0] } ?? "")"
            )
        }
    }

    @Test func whatIsTypedInCodeIsShownAsReadingItWould() throws {
        let markdown = "one ![a](bc.png) two\n\n```swift\nlet a = 1\n```\n\nthree"
        for (word, inWord) in [("bc.png", 1), ("swift", 5), ("let", 1), (" two", 1)] {
            // Arrange
            let source = try offset(of: word, in: markdown) + inWord
            var screen = screen(markdown, cursor: source)
            var typed = Array(markdown.utf8)
            typed.insert(contentsOf: Array("é".utf8), at: source)
            let after = String(bytes: typed, encoding: .utf8) ?? ""

            // Act
            let taken = screen.parts.take(source ..< source, with: "é", in: screen.string)
            screen.text.replaceCharacters(in: try #require(taken).place, with: "é")

            // Assert
            let whole = self.screen(after, cursor: source + 2)
            #expect(screen.text.string == whole.text.string, "\(word)")
            // Another language has other colors, and so other pieces.
            let place = { (screen: Screen) in screen.parts.place(ofSource: source + 2, in: screen.string) }
            #expect(place(screen) == place(whole), "\(word)")
        }
    }

    @Test func aChangeToMoreThanPlainTextWaitsForAReading() {
        var screen = screen(Self.sample)
        let mark = screen.parts.take(0 ..< 1, with: "", in: screen.string)
        let newline = screen.parts.take(3 ..< 3, with: "\n", in: screen.string)
        #expect(mark == nil && newline == nil)
    }

    private func pane(_ markdown: String) -> MarkdownPane {
        let pane = MarkdownPane(MarkdownEditingView())
        pane.frame = NSRect(x: 0, y: 0, width: 600, height: 500)
        pane.layoutSubtreeIfNeeded()
        pane.textView.textStorage?.setAttributedString(screen(markdown).text)
        pane.textView.settle()
        return pane
    }

    @Test func textIsWhereItIsWithItsBulletsMark() throws {
        for (markdown, mark) in [("- one", "-"), ("12) one", "12)"), ("* a\n  1. one", "1.")] {
            // Arrange
            let pane = pane(markdown), storage = try #require(pane.textView.textStorage)
            let text = pane.textView.string as NSString
            let before = pane.frame(of: text.range(of: "one"))

            // Act
            let all = NSRange(location: 0, length: text.length)
            storage.removeAttribute(.markdownHidden, range: all)
            storage.enumerateAttribute(.markdownBullet, in: all) { isBullet, range, _ in
                if isBullet != nil {
                    storage.addAttribute(.markdownHidden, value: true, range: range)
                }
            }

            // Assert
            let shown = pane.frame(of: text.range(of: mark, options: .backwards))
            let after = pane.frame(of: text.range(of: "one"))
            #expect(abs(after.minX - before.minX) < 0.5 && after.minY == before.minY, "\(mark)")
            #expect(shown.width > 2 && shown.maxX < after.minX, "\(mark)")
        }
    }

    @Test func hiddenMarksTakeNoRoom() {
        // Arrange
        let pane = pane("a **b** c"), plain = self.pane("a b c")
        let text = pane.textView.string as NSString
        let end = pane.frame(of: text.range(of: "c")).minX

        // Act
        pane.textView.textStorage?.removeAttribute(
            .markdownHidden, range: NSRange(location: 0, length: text.length)
        )

        // Assert
        #expect(text as String == "a **b** c\n")
        #expect(pane.frame(of: text.range(of: "**")).width > 5)
        #expect(pane.frame(of: text.range(of: "c")).minX > end + 10)
        // The room between a bold letter and a plain one can differ from that between two plain ones.
        #expect(abs(end - plain.frame(of: NSRange(location: 4, length: 1)).minX) < 2)
    }

    /// AppKit puts a cell in the wrong place when the first character in it isn't laid out.
    @Test func aRowsCellsAreSideBySide() {
        let pane = pane("| plain | **bold** | `code` | |\n|---|---|---|---|\n| one | *two* | [three](x) | |")
        let text = pane.textView.string as NSString
        for row in [["plain", "bold", "code"], ["one", "two", "three"]] {
            let frames = row.map { pane.frame(of: text.range(of: $0)) }
            #expect(frames.allSatisfy { abs($0.midY - frames[0].midY) < 3 }, "\(frames)")
            #expect(frames[0].maxX < frames[1].minX && frames[1].maxX < frames[2].minX, "\(frames)")
        }
    }

    @Test func aHeadingsMarksStayInsideTheText() {
        for level in 1 ... 6 {
            // Arrange
            let pane = pane(String(repeating: "#", count: level) + " Heading\n\ntext")
            let text = pane.textView.string as NSString
            let left = pane.frame(of: text.range(of: "text")).minX
            let hidden = pane.frame(of: text.range(of: "Heading"))

            // Act
            pane.textView.textStorage?.removeAttribute(
                .markdownHidden, range: NSRange(location: 0, length: text.length)
            )

            // Assert
            let shown = pane.frame(of: text.range(of: "Heading"))
            #expect(abs(hidden.minX - left) < 1 && shown.minX > left + 5, "level \(level)")
            #expect(abs(pane.frame(of: NSRange(location: 0, length: 1)).minX - left) < 1, "level \(level)")
            #expect(shown.minY == hidden.minY && shown.height == hidden.height, "level \(level)")
        }
    }
}
