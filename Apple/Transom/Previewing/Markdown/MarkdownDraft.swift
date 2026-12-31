#if os(macOS)
import AppKit
import TransomCore

/// The text of a part while it's being put together, with where everything in it is from.
nonisolated final class MarkdownDraft {
    let text = NSMutableAttributedString()
    private(set) var pieces: [MarkdownPart.Piece] = []
    private(set) var leaves: [MarkdownPart.Leaf] = []
    /// Where the part starts in the file.
    private let start: Int
    private let firstBlock: Int32
    private let runs: MarkdownRuns

    init(of part: transom.PreviewPart, runs: MarkdownRuns) {
        start = Int(part.source.start.value)
        firstBlock = part.block
        self.runs = runs
    }

    var length: Int {
        text.length
    }

    private func source(_ range: transom.ByteRange) -> Range<Int> {
        let from = Int(range.start.value) - start
        return from ..< max(Int(range.end.value) - start, from)
    }

    /// Adds the text of a block. `size` is nil for a block of code.
    func addRuns(of block: transom.PreviewBlock, size: CGFloat?, base: MarkdownRuns.Attributes, isBold: Bool = false) {
        for number in block.firstRun ..< block.firstRun + block.runCount {
            let run = runs.preview.runs()[Int(number)]
            let from = length
            let hasBox = size != nil && MarkdownRuns.hasBox(run)
            // Room for the edges of the box.
            if hasBox, number > block.firstRun, from > 0 {
                text.addAttribute(.kern, value: 3, range: NSRange(location: from - 1, length: 1))
            }
            text.append(runs.text(of: run, size: size, base: base, isBold: isBold))
            if hasBox, length > from {
                text.addAttribute(.kern, value: 4, range: NSRange(location: length - 1, length: 1))
            }
            pieces.append(MarkdownPart.Piece(
                place: NSRange(location: from, length: length - from), source: source(run.source),
                isVerbatim: run.isVerbatim
            ))
        }
    }

    func addNewline(_ attributes: MarkdownRuns.Attributes) {
        text.append(NSAttributedString(string: "\n", attributes: attributes))
    }

    /// Only some room, in the boxes that are around it.
    func addSpacer(_ height: CGFloat, in boxes: [NSTextBlock]) {
        let style = NSMutableParagraphStyle()
        style.textBlocks = boxes
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        addNewline([.font: NSFont.systemFont(ofSize: 2), .paragraphStyle: style])
    }

    func style(_ style: NSParagraphStyle, from: Int) {
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: from, length: length - from))
    }

    /// Takes note that a block's text is what was added since `from`.
    func addLeaf(_ index: Int32, _ block: transom.PreviewBlock, from: Int) {
        leaves.append(MarkdownPart.Leaf(
            block: Int(index - firstBlock), place: NSRange(location: from, length: length - from),
            source: source(block.source)
        ))
    }

    func dropLeaves(from place: Int) {
        leaves.removeAll { $0.place.location >= place }
    }

    /// Puts something in front of a paragraph that's already there.
    func insert(_ added: NSAttributedString, at place: Int) {
        guard place < length, added.length > 0 else {
            return
        }
        let new = NSMutableAttributedString(attributedString: added)
        if let style = text.attribute(.paragraphStyle, at: place, effectiveRange: nil) {
            new.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: new.length))
        }
        text.insert(new, at: place)
        func moved(_ range: NSRange) -> NSRange {
            range.location >= place ? NSRange(location: range.location + new.length, length: range.length) : range
        }
        pieces = pieces.map { .init(place: moved($0.place), source: $0.source, isVerbatim: $0.isVerbatim) }
        leaves = leaves.map { .init(block: $0.block, place: moved($0.place), source: $0.source) }
    }

    /// Changes the room after what was last added, when it's inside as many boxes as `depth`.
    func setLastSpacing(_ spacing: CGFloat, atDepth depth: Int) {
        guard length > 0 else {
            return
        }
        let last = (text.string as NSString).paragraphRange(for: NSRange(location: length - 1, length: 0))
        guard let style = text.attribute(.paragraphStyle, at: last.location, effectiveRange: nil) as? NSParagraphStyle,
              style.textBlocks.count == depth, let changed = style.mutableCopy() as? NSMutableParagraphStyle else {
            return
        }
        changed.paragraphSpacing = spacing
        text.addAttribute(.paragraphStyle, value: changed, range: last)
    }
}
#endif
