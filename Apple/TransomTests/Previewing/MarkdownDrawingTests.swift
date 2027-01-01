import AppKit
import Testing
@testable import Transom
import TransomKit

/// Lays out and draws previews in a view that's in no window. AppKit ends the app when it's given boxes and tables
/// that it doesn't expect, so what matters most is that all of these come to an end.
@MainActor
struct MarkdownDrawingTests {
    private func draw(_ markdown: String, width: CGFloat = 600) async -> MarkdownPane {
        let pane = MarkdownPane()
        pane.frame = NSRect(x: 0, y: 0, width: width, height: 500)
        pane.layoutSubtreeIfNeeded()
        let update = await MarkdownReading.read(.init(
            text: DocumentText(markdown), look: MarkdownLook(for: pane, tabColumns: 4), toggled: [], shown: nil,
            isAllNew: false
        ))
        let text = NSMutableAttributedString()
        update.parts.forEach { text.append($0.text) }
        pane.textView.textStorage?.setAttributedString(text)
        pane.textView.settle()
        let area = pane.textView.bounds
        if let image = pane.textView.bitmapImageRepForCachingDisplay(in: area) {
            pane.textView.cacheDisplay(in: area, to: image)
        }
        return pane
    }

    private static let blocks = [
        "text", "# One", "## Two", "### Three", "***", "```php\n$a = 1;\n\n$b;\n```", "- a\n- b\n  1. c", "- [ ] x",
        "> quote\n>\n> > more", "> [!NOTE]\n> note", "| a | b |\n|---|---|\n| 1 | 2 |",
        "<table><tr><td rowspan=2>a<td><ul><li>b</ul><tr><td><table><tr><td>c</table></table>",
        "<table><tr><td colspan=9>a</table>",
        "<details open><summary><h3>s</h3></summary>\n\n| a |\n|---|\n\n</details>",
        "<dl><dt>a<dd>b</dl>", "![x](y.png)", "<table><tr><td></table>", "<ul><li><table><tr><td>x</table></ul>",
    ]

    @Test func everyPairOfBlocksIsDrawn() async {
        var all: [String] = []
        for first in Self.blocks {
            for second in Self.blocks {
                all += [first, second]
            }
        }
        #expect(await draw(all.joined(separator: "\n\n")).textView.frame.height > 1000)
    }

    @Test func everyBlockIsDrawnInsideOthers() async {
        for block in Self.blocks {
            let inner = block.split(separator: "\n", omittingEmptySubsequences: false)
            let quoted = inner.map { "> \($0)" }.joined(separator: "\n")
            let listed = "- item\n\n" + inner.map { "  \($0)" }.joined(separator: "\n")
            #expect(await draw([quoted, listed].joined(separator: "\n\n"), width: 90).textView.frame.height > 0)
        }
    }

    @Test func aTableIsAsWideAsItsTextUntilThereIsNoRoom() async throws {
        let long = String(repeating: "word ", count: 80)
        for (text, isWide) in [("b", false), (long, true)] {
            // Act
            let pane = await draw("| a | b |\n|---|---|\n| a | \(text) |")
            let last = try #require(pane.textView.textStorage?.length) - 2

            // Assert
            let manager = try #require(pane.textView.layoutManager)
            let line = manager.lineFragmentRect(forGlyphAt: last, effectiveRange: nil)
            let room = try #require(pane.textView.textContainer?.size.width)
            #expect(line.maxX <= room)
            #expect((line.maxX > room * 0.9) == isWide)
        }
    }

    /// Whether a line ends in the middle of a word.
    private func breaksWords(_ pane: MarkdownPane) throws -> Bool {
        let manager = try #require(pane.textView.layoutManager), text = pane.textView.string as NSString
        var isBroken = false
        manager.enumerateLineFragments(
            forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)
        ) { _, _, _, glyphs, _ in
            let end = NSMaxRange(manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            let last = text.substring(with: NSRange(location: end - 1, length: 1))
            let isInWord = end < text.length && !" \n".contains(last)
            isBroken = isBroken || isInWord
        }
        return isBroken
    }

    @Test func aNarrowTablesTextShrinksBeforeItsWordsBreak() async throws {
        // Arrange
        let table = """
        | to the knowing | not | and even | riches | to the discerning | not | and even |
        |---|---|---|---|---|---|---|
        | 3045 | 3808 | 1571 | 6239 | 995 | 3808 | 1571 |
        """
        func size(_ pane: MarkdownPane) -> CGFloat? {
            (pane.textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize
        }

        // Act
        let wide = await draw(table, width: 900), narrow = await draw(table, width: 440)

        // Assert
        let full = try #require(size(wide))
        #expect(try size(narrow) ?? full < full && !breaksWords(narrow) && !breaksWords(wide))

        // With room again, it's as large as it was.
        narrow.frame.size.width = 900
        narrow.layoutSubtreeIfNeeded()
        #expect(size(narrow) == full)
    }

    /// A table can be replaced after it's laid out and before its text gets another size, as when all of the preview
    /// gets another look.
    @Test func aTableThatIsGoneIsLeftAlone() throws {
        // Arrange
        let view = MarkdownTextView(), font = NSFont.systemFont(ofSize: 14)
        view.textStorage?.setAttributedString(NSAttributedString(string: "text", attributes: [.font: font]))
        let gone = MarkdownTable(columns: 1)
        gone.scale = 0.7

        // Act
        for place in [0, 2, 40] {
            (view.layoutManager as? MarkdownLayoutManager)?.tablesToScale.append((gone, place))
        }
        view.scaleTables()

        // Assert
        var range = NSRange()
        let attributes = try #require(view.textStorage).attributes(at: 0, effectiveRange: &range)
        #expect(attributes[.font] as? NSFont == font && attributes[.markdownFullFont] == nil)
        #expect(range == NSRange(location: 0, length: 4))
    }

    @Test func roomBetweenLinesIsOnBothSidesOfTheText() throws {
        // Arrange
        let view = MarkdownTextView(), style = NSMutableParagraphStyle()
        view.fit(width: 400, room: 300)
        func baseline(_ spacing: CGFloat) throws -> CGFloat {
            style.lineSpacing = spacing
            view.textStorage?.setAttributedString(NSAttributedString(string: "text", attributes: [
                .font: NSFont.systemFont(ofSize: 14), .paragraphStyle: style.copy(),
            ]))
            view.settle()
            return try #require(view.layoutManager).location(forGlyphAt: 0).y
        }

        // Act
        let tight = try baseline(0), loose = try baseline(20)

        // Assert
        #expect(loose == tight + 10)
    }
}
