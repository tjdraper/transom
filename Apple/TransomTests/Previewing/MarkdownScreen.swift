import AppKit
@testable import Transom
import TransomCore
import TransomKit

/// What a Markdown file's preview has on screen for editing, without a view.
@MainActor
struct MarkdownScreen {
    var parts = MarkdownParts()
    let text = NSMutableAttributedString()
    var string: NSString { text.string as NSString }

    init(
        _ markdown: String, cursor: Int = 0, ends: [Int] = [], isBlockAsCode: Bool = false,
        in look: MarkdownLook = MarkdownLook(for: NSView(), tabColumns: 4, isEditing: true)
    ) {
        let update = MarkdownReading.readNow(.init(
            text: DocumentText(markdown), look: look, toggled: [], shown: nil, isAllNew: false, cursor: cursor,
            ends: ends, isBlockAsCode: isBlockAsCode
        ))
        update.parts.forEach { text.append($0.text) }
        _ = parts.replace(update.replaced, with: update.parts, sources: update.sources)
    }

    /// How many bytes come before some text.
    static func offset(of text: String, in markdown: String) -> Int {
        markdown.range(of: text).map { markdown.utf8.distance(from: markdown.startIndex, to: $0.lowerBound) } ?? 0
    }
}
