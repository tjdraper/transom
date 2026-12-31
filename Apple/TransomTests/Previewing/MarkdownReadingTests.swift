import AppKit
import Testing
@testable import Transom
import TransomCore
import TransomKit

@MainActor
struct MarkdownReadingTests {
    private let look = MarkdownLook(for: NSView(), tabColumns: 4)

    /// What's on screen after each text, with only what changed made again each time.
    private struct Screen {
        var parts = MarkdownParts()
        var shown: MarkdownReading.Shown?
        let text = NSMutableAttributedString()
        var lastMade = 0

        mutating func show(_ markdown: String, _ look: MarkdownLook) async {
            let update = await MarkdownReading.read(.init(
                text: DocumentText(markdown), look: look, toggled: parts.toggled, shown: shown, isAllNew: false
            ))
            shown = update.shown
            lastMade = update.parts.count
            let made = NSMutableAttributedString()
            update.parts.forEach { made.append($0.text) }
            text.replaceCharacters(
                in: parts.replace(update.replaced, with: update.parts, sources: update.sources), with: made
            )
        }
    }

    private func screen(_ markdown: String) async -> Screen {
        var screen = Screen()
        await screen.show(markdown, look)
        return screen
    }

    @Test func onlyWhatChangedIsMadeAgain() async {
        // Arrange
        let blocks = (1 ... 40).map { "Paragraph *\($0)* with `code`\n\n- item\n\n| a |\n|---|\n| \($0) |" }
        var screen = await screen(blocks.joined(separator: "\n\n"))
        #expect(screen.lastMade == 120)
        var generator = SystemRandomNumberGenerator()
        var current = blocks

        for _ in 0 ..< 60 {
            // Act
            let place = Int.random(in: 0 ..< current.count, using: &generator)
            switch Int.random(in: 0 ..< 3, using: &generator) {
            case 0: current[place] += "\n\nmore"
            case 1 where current.count > 2: current.remove(at: place)
            default: current.insert("# New \(place)", at: place)
            }
            let markdown = current.joined(separator: "\n\n")
            await screen.show(markdown, look)

            // Assert
            let whole = await self.screen(markdown)
            #expect(screen.lastMade <= 4)
            #expect(screen.text.string == whole.text.string)
            #expect(screen.parts.places == whole.parts.places && screen.parts.sources == whole.parts.sources)
        }
    }

    @Test func aPlaceOnScreenIsFromAPlaceInTheFile() async throws {
        let markdown = "# Héading\n\n- [ ] a **bold** 日本 &amp; word\n\n> quoted\n> line\n\n```\ncode\n  here\n```\n"
        let screen = await screen(markdown)
        let text = screen.text.string as NSString
        for (word, inside) in [("Héading", 3), ("bold", 2), ("日本", 1), ("word", 1), ("line", 0), ("here", 4)] {
            // Act
            let place = text.range(of: word).location + inside
            let source = try #require(screen.parts.source(at: place, in: text))

            // Assert
            let whole = markdown as NSString
            let expected = whole.substring(to: whole.range(of: word).location + inside)
            #expect(source == expected.utf8.count, "\(word)")
        }
    }

    @Test func detailsStayAsSomeoneLeftThem() async {
        // Arrange
        let markdown = "<details><summary>More</summary>\n\nhidden\n\n</details>"
        var screen = await screen(markdown)
        #expect(!screen.text.string.contains("hidden"))

        // Act
        screen.parts.toggle(0, inPart: 0)
        await screen.show(markdown.replacing("hidden", with: "shown"), look)
        await screen.show("Above\n\n" + markdown.replacing("hidden", with: "shown"), look)

        // Assert
        #expect(screen.text.string.contains("shown"))
    }

    @Test func whatRunsIsOnlyText() async {
        let screen = await screen("""
        <script>alert(1)</script>

        <iframe src="https://example.com/a"></iframe><object data="x"></object><form><input></form>

        <a href="javascript:alert(1)" onclick="alert(2)" style="color: red">link</a>
        """)
        let shown = screen.text.string
        #expect(shown.contains("<script>alert(1)</script>"))
        #expect(shown.contains("<iframe src=\"https://example.com/a\"></iframe><object data=\"x\"></object>"))
        #expect(!shown.contains("onclick"))
    }

    @Test func aHeadingHasRoomBetweenItsLinesInProportion() {
        let ratio = look.roomBetweenLines(size: 28) / look.roomBetweenLines(size: 14)
        #expect(look.roomBetweenLines(size: 14) > 3 && ratio > 1.8 && ratio < 2.2)
    }

    @Test func copyingGivesPlainText() async {
        let screen = await screen("one\\\ntwo ![a cat](cat.png)")
        #expect(MarkdownTextView.plain(screen.text) == "one\ntwo a cat\n")
    }

    @Test func anImageFitsAsInABrowser() {
        func size(_ width: Double, _ height: Double, isPercent: Bool = false) -> CGSize {
            MarkdownImageAttachment.fitted(
                NSSize(width: 200, height: 100), width: .init(value: width, isPercent: isPercent),
                height: .init(value: height, isPercent: false), in: 400
            )
        }
        #expect(size(0, 0) == CGSize(width: 200, height: 100))
        #expect(size(100, 0) == CGSize(width: 100, height: 50))
        #expect(size(0, 25) == CGSize(width: 50, height: 25))
        #expect(size(50, 0, isPercent: true) == CGSize(width: 200, height: 100))
        #expect(size(800, 0) == CGSize(width: 400, height: 200))
    }
}

struct MarkdownTableTests {
    private func shared(_ columns: [(CGFloat, CGFloat)], in room: CGFloat) -> [CGFloat] {
        MarkdownTable.shared(columns.map { .init(least: $0.0, most: $0.1) }, in: room)
    }

    @Test func columnsAreAsWideAsTheirText() {
        #expect(shared([(10, 20), (30, 100)], in: 500) == [20, 100])
    }

    @Test func columnsShareTheRoomWithoutBreakingWords() {
        #expect(shared([(20, 20), (50, 1000)], in: 200) == [20, 180])
        #expect(shared([(50, 150), (50, 150)], in: 200) == [100, 100])
        #expect(shared([(100, 100), (300, 900)], in: 200) == [50, 150])
    }
}

struct MarkdownFollowingTests {
    @Test func blocksOnOneLineMoveTogether() {
        // Arrange. Ten bytes to a line.
        let blocks = [(0, 0 ..< 9), (10, 20 ..< 25), (20, 25 ..< 29), (30, 40 ..< 65), (40, 70 ..< 72)].map {
            MarkdownParts.Block(place: NSRange(location: $0.0, length: 10), source: $0.1)
        }

        // Act
        let bands = MarkdownFollowing.bands(blocks) { Int64($0 / 10) }

        // Assert
        #expect(bands == [
            .init(place: NSRange(location: 0, length: 10), lines: 0 ..< 1),
            .init(place: NSRange(location: 10, length: 20), lines: 2 ..< 3),
            .init(place: NSRange(location: 30, length: 10), lines: 4 ..< 7),
            .init(place: NSRange(location: 40, length: 10), lines: 7 ..< 8),
        ])
    }

    @Test func whatIsBetweenMovesEvenly() {
        #expect(MarkdownFollowing.between(100, 200, 5, from: 0, to: 10) == 150)
        #expect(MarkdownFollowing.between(100, 200, 50, from: 0, to: 10) == 200)
        #expect(MarkdownFollowing.between(100, 200, 5, from: 10, to: 10) == 100)
    }
}
