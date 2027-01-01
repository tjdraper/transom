#if os(macOS)
import AppKit
import TransomCore

/// The text of a part while it's being put together, with where everything in it is from.
nonisolated final class MarkdownDraft {
    let text = NSMutableAttributedString()
    var pieces: [MarkdownPart.Piece] = []
    private(set) var leaves: [MarkdownPart.Leaf] = []
    private(set) var written = MarkdownPart.Written()
    /// Where the cursor and the selection's other end are, for editing.
    private let cursors: [Int]
    /// Where the part starts in the file.
    private let start: Int
    private let firstBlock: Int32
    let runs: MarkdownRuns

    init(of part: transom.PreviewPart, runs: MarkdownRuns, cursors: [Int]) {
        self.cursors = cursors.map { $0 - Int(part.source.start.value) }
        start = Int(part.source.start.value)
        firstBlock = part.block
        self.runs = runs
    }

    var length: Int {
        text.length
    }

    func source(_ range: transom.ByteRange) -> Range<Int> {
        let from = Int(range.start.value) - start
        return from ..< max(Int(range.end.value) - start, from)
    }

    /// Adds the text of a block. `size` is nil for a block of code.
    func addRuns(of block: transom.PreviewBlock, size: CGFloat?, base: MarkdownRuns.Attributes, isBold: Bool = false) {
        var lastShown = length
        var isAfterImageCode = false
        let areFencesShown = [.Code, .FrontMatter].contains(block.kind) && showsFences(of: block)
        for number in block.firstRun ..< block.firstRun + block.runCount {
            let run = runs.preview.runs()[Int(number)]
            if run.kind == .ImageCode {
                isAfterImageCode = addImageCode(run, base: base) || isAfterImageCode
                continue
            }
            guard run.kind != .Fence || areFencesShown else {
                continue
            }
            if isAfterImageCode, run.kind != .Mark, run.textLength > 0 {
                isAfterImageCode = false
                if run.kind != .Break {
                    addLineBreak(base)
                }
            }
            let from = length
            let hasBox = size != nil && MarkdownRuns.hasBox(run)
            // Room for the edges of the box.
            if hasBox, number > block.firstRun, from > 0 {
                text.addAttribute(.kern, value: 3, range: NSRange(location: max(lastShown, 1) - 1, length: 1))
            }
            text.append(runs.text(of: run, size: size, base: base, isBold: isBold))
            if hasBox, length > from {
                text.addAttribute(.kern, value: 4, range: NSRange(location: length - 1, length: 1))
            }
            if run.kind == .Reference {
                // The mark after it has its place in the file, and takes its place on screen.
                text.addAttribute(.markdownBullet, value: true, range: NSRange(location: from, length: length - from))
                continue
            }
            pieces.append(MarkdownPart.Piece(
                place: NSRange(location: from, length: length - from), source: source(run.source),
                isVerbatim: run.isVerbatim, span: run.kind == .Mark ? source(run.span) : nil
            ))
            if run.kind != .Mark {
                lastShown = length
            }
        }
    }

    private func isWritten(_ range: Range<Int>) -> Bool {
        written.sources.append(range)
        let isShown = !written.around(cursors).isDisjoint(with: [written.sources.count - 1])
        if isShown {
            written.shown.insert(written.sources.count - 1)
        }
        return isShown
    }

    /// Whether the cursor is in something that's edited as its code.
    func showsWritten(_ block: transom.PreviewBlock) -> Bool {
        let range = source(block.source)
        written.chosen = block.isChosen ? range : written.chosen
        written.whole.insert(written.sources.count)
        return isWritten(range)
    }

    private func showsFences(of block: transom.PreviewBlock) -> Bool {
        let all = block.firstRun ..< block.firstRun + block.runCount
        guard let fence = all.lazy.map({ [runs] in runs.preview.runs()[Int($0)] }).first(where: { $0.kind == .Fence })
        else {
            return false
        }
        return isWritten(source(fence.span))
    }

    /// Breaks the line, and not the paragraph.
    private func addLineBreak(_ base: MarkdownRuns.Attributes) {
        let font = runs.look.prose(size: runs.look.textSize, isBold: false, isItalic: false)
        text.append(NSAttributedString(string: "\u{2028}", attributes: base.merging([.font: font]) { $1 }))
    }

    /// Adds what the image that was last added is written with, on a line below it. False when it doesn't show.
    private func addImageCode(_ run: transom.PreviewRun, base: MarkdownRuns.Attributes) -> Bool {
        guard isWritten(source(run.source)) else {
            return false
        }
        // The cursor goes in front of the image, or into its code.
        if let image = pieces.indices.last {
            pieces[image].place.length = 0
        }
        addLineBreak(base)
        let from = length
        text.append(runs.imageCode(run, base: base))
        pieces.append(MarkdownPart.Piece(
            place: NSRange(location: from, length: length - from), source: source(run.source),
            isVerbatim: run.isVerbatim, isImageCode: true
        ))
        return true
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

    /// Where a place in the file is from the start of its part.
    func inPart(_ place: transom.ByteOffset) -> Int {
        Int(place.value) - start
    }

    /// Gives the cursor a place on something without text.
    func addPlace(for block: transom.PreviewBlock, at place: Int) {
        pieces.append(MarkdownPart.Piece(
            place: NSRange(location: place, length: 0), source: source(block.source), isVerbatim: false
        ))
    }

    /// Takes note that some text stands for all of a block.
    func addPiece(for block: transom.PreviewBlock, from: Int, to end: Int) {
        pieces.append(MarkdownPart.Piece(
            place: NSRange(location: from, length: end - from), source: source(block.source), isVerbatim: false
        ))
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
        for index in pieces.indices {
            pieces[index].place = moved(pieces[index].place)
        }
        for index in leaves.indices {
            leaves[index].place = moved(leaves[index].place)
        }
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
