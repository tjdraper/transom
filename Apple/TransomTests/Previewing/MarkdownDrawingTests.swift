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
}
