#if os(macOS)
import AppKit
import TransomCore

/// Keeps the code and the preview of a Markdown file at the same part of the text.
final class MarkdownFollowing {
    /// Some whole lines of the code, and what they look like.
    struct Band: Equatable {
        var place: NSRange
        var lines: Range<Int64>
    }

    private unowned let pane: MarkdownPane
    private weak var editor: EditorView?
    private var bands: [Band] = []
    // Whether one side is being moved to follow the other, which mustn't then follow back.
    private var isMoving = false
    private var lastTop: CGFloat?
    private var lastCursor: transom.ByteOffset?

    init(in pane: MarkdownPane) {
        self.pane = pane
    }

    var isOn: Bool {
        editor != nil && Settings.shared.display[.scrollsTogether]
    }

    func follow(_ editor: EditorView?) {
        self.editor = editor
        lastTop = nil
        lastCursor = editor.map(cursor)
    }

    private func cursor(of editor: EditorView) -> transom.ByteOffset {
        editor.canvas.textView.primarySelection().head
    }

    // MARK: What belongs together

    /// Takes the blocks of a text that's now on screen, as the code has it.
    func take(_ blocks: [MarkdownParts.Block], of text: transom.Rope) {
        bands = Self.bands(blocks) { text.line(transom.ByteOffset(value: Int64($0))).value }
        refollow()
    }

    /// Blocks that share a line move as one.
    static func bands(_ blocks: [MarkdownParts.Block], line: (Int) -> Int64) -> [Band] {
        var bands: [Band] = []
        for block in blocks {
            let first = line(block.source.lowerBound)
            let end = max(line(block.source.upperBound), first) + 1
            if let last = bands.last, first < last.lines.upperBound {
                bands[bands.count - 1].place = NSUnionRange(last.place, block.place)
                bands[bands.count - 1].lines = last.lines.lowerBound ..< max(end, last.lines.upperBound)
            } else {
                bands.append(Band(place: block.place, lines: first ..< end))
            }
        }
        return bands
    }

    /// How far down a line starts in the code.
    private func top(ofLine line: Int64, in editor: EditorView) -> CGFloat {
        let document = editor.canvas.document
        let height = editor.canvas.surface.font.rowHeight
        guard line < document.lines() else {
            return editor.canvas.surface.contentHeight
        }
        return CGFloat(editor.canvas.textView.position(document.startOf(transom.LineIndex(value: line))).row) * height
    }

    /// What a place in the code is beside in the preview, both from their tops.
    private func previewPlace(forCode place: CGFloat, in editor: EditorView) -> CGFloat {
        let after = bands.partitionPoint { top(ofLine: $0.lines.lowerBound, in: editor) <= place }
        guard after > 0 else {
            guard let first = bands.first else {
                return 0
            }
            return Self.between(
                0, pane.frame(of: first.place).minY, place, from: 0, to: top(ofLine: first.lines.lowerBound, in: editor)
            )
        }
        let band = bands[after - 1], frame = pane.frame(of: band.place)
        let start = top(ofLine: band.lines.lowerBound, in: editor), end = top(ofLine: band.lines.upperBound, in: editor)
        guard place >= end else {
            return Self.between(frame.minY, frame.maxY, place, from: start, to: end)
        }
        guard after < bands.count else {
            return frame.maxY + place - end
        }
        return Self.between(
            frame.maxY, pane.frame(of: bands[after].place).minY, place, from: end,
            to: top(ofLine: bands[after].lines.lowerBound, in: editor)
        )
    }

    private func codePlace(forPreview place: CGFloat, in editor: EditorView) -> CGFloat {
        let after = bands.partitionPoint { pane.frame(of: $0.place).minY <= place }
        guard after > 0 else {
            guard let first = bands.first else {
                return 0
            }
            return Self.between(
                0, top(ofLine: first.lines.lowerBound, in: editor), place, from: 0, to: pane.frame(of: first.place).minY
            )
        }
        let band = bands[after - 1], frame = pane.frame(of: band.place)
        let start = top(ofLine: band.lines.lowerBound, in: editor), end = top(ofLine: band.lines.upperBound, in: editor)
        guard place >= frame.maxY else {
            return Self.between(start, end, place, from: frame.minY, to: frame.maxY)
        }
        guard after < bands.count else {
            return end + place - frame.maxY
        }
        return Self.between(
            end, top(ofLine: bands[after].lines.lowerBound, in: editor), place, from: frame.maxY,
            to: pane.frame(of: bands[after].place).minY
        )
    }

    /// As far between two values as `place` is between `from` and `to`.
    static func between(_ low: CGFloat, _ high: CGFloat, _ place: CGFloat, from: CGFloat, to end: CGFloat) -> CGFloat {
        end > from ? low + (high - low) * min(max((place - from) / (end - from), 0), 1) : low
    }

    // MARK: Scrolling

    private func codeTop(of editor: EditorView) -> CGFloat {
        max(editor.scrollView.contentView.bounds.minY, 0)
    }

    private func furthestCodeTop(of editor: EditorView) -> CGFloat {
        max((editor.scrollView.documentView?.frame.height ?? 0) - editor.scrollView.contentView.bounds.height, 0)
    }

    /// From here on, the two sides are brought together, so that both are at their ends at once.
    private func lastStretch(of editor: EditorView) -> (code: CGFloat, preview: CGFloat) {
        let start = max(furthestCodeTop(of: editor) - editor.scrollView.contentView.bounds.height, 0)
        return (start, min(previewPlace(forCode: start, in: editor), pane.furthestTop))
    }

    /// The code was scrolled, its cursor moved, or something was typed.
    func codeMoved() {
        guard let editor, !isMoving else {
            return
        }
        let top = codeTop(of: editor), cursor = cursor(of: editor)
        defer {
            lastTop = top
            lastCursor = cursor
        }
        guard isOn, !bands.isEmpty else {
            return
        }
        if top != lastTop {
            scrollPreview(toCode: top, in: editor)
        }
        if let lastCursor, lastCursor != cursor {
            revealCursor(in: editor)
        }
    }

    /// Goes back to the same place after either side was laid out again.
    func refollow() {
        guard let editor, isOn, !bands.isEmpty, pane.window != nil else {
            return
        }
        scrollPreview(toCode: codeTop(of: editor), in: editor)
        if editor.window?.firstResponder === editor.canvas {
            revealCursor(in: editor)
        }
    }

    private func scrollPreview(toCode top: CGFloat, in editor: EditorView) {
        let last = lastStretch(of: editor)
        pane.scroll(to: top <= last.code ? previewPlace(forCode: top, in: editor) : Self.between(
            last.preview, pane.furthestTop, top, from: last.code, to: furthestCodeTop(of: editor)
        ))
    }

    func previewScrolled() {
        guard let editor, isOn, !bands.isEmpty else {
            return
        }
        let last = lastStretch(of: editor), furthest = furthestCodeTop(of: editor)
        let top = pane.top <= last.preview ? codePlace(forPreview: pane.top, in: editor)
            : Self.between(last.code, furthest, pane.top, from: last.preview, to: pane.furthestTop)
        isMoving = true
        let clip = editor.scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(top, 0), furthest)))
        editor.scrollView.reflectScrolledClipView(clip)
        isMoving = false
        lastTop = codeTop(of: editor)
    }

    private func revealCursor(in editor: EditorView) {
        let line = editor.canvas.document.lineOf(cursor(of: editor)).value
        let after = bands.partitionPoint { $0.lines.lowerBound <= line }
        guard after > 0 else {
            return
        }
        let band = bands[after - 1], frame = pane.frame(of: band.place)
        let room = pane.scrollView.contentView.bounds.height
        guard frame.height > room else {
            pane.reveal(band.place)
            return
        }
        // Only a part of it fits, so that's the one with the cursor.
        let place = previewPlace(forCode: top(ofLine: line, in: editor), in: editor)
        if place < pane.top || place > pane.top + room - 40 {
            pane.scroll(to: place - room / 3)
        }
    }

    /// Puts the cursor where something in the preview is from. The preview stays as it is, under the pointer.
    func goToCode(at source: Int) {
        guard let editor, isOn, editor.canvas.file.isReady else {
            return
        }
        isMoving = true
        let offset = transom.ByteOffset(value: min(Int64(source), editor.canvas.document.byteCount()))
        editor.canvas.select { $0.setSelection(offset, offset) }
        editor.canvas.didMoveSelection(isFarAway: true)
        isMoving = false
        lastTop = codeTop(of: editor)
        lastCursor = cursor(of: editor)
    }
}
#endif
