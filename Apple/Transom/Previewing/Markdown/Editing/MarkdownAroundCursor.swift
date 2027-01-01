#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Marks, fences, and the code of images, HTML, and the like, which only show while a cursor is in what they belong to.
extension MarkdownEditing {
    /// Shows what the code, the image, or the HTML that a cursor is in is written with.
    func showWritten() {
        isShowingWhile {
            keepingLine {
                guard let preview, preview.showWritten(at: ends) else {
                    return
                }
                view.setSelectedRange(place(of: canvas.textView.primarySelection()))
                // AppKit leaves out the lower edge of a box that grew.
                view.needsDisplay = true
            }
        }
    }

    /// Shows the marks of what the cursors are in, and hides the others.
    func showMarks() {
        guard let parts = preview?.parts, let storage = view.textStorage else {
            return
        }
        let spans = spans
        let here = Set(ends.map(parts.part(ofSource:)))
        var changed: [(NSRange, isShown: Bool)] = []
        var stillShown: Set<UUID> = []
        for (index, part) in parts.parts.enumerated() where here.contains(index) || withMarks.contains(part.id) {
            for piece in part.pieces {
                guard let span = piece.span, piece.place.length > 0 else {
                    continue
                }
                let start = parts.sources[index]
                let range = transom.ByteRange(
                    start: .init(value: Int64(span.lowerBound + start)),
                    end: .init(value: Int64(span.upperBound + start))
                )
                let isShown = spans.contains { transom.MarkdownPreview.showsMark(range, $0.anchor, $0.head) }
                let place = NSRange(location: piece.place.location + parts.places[index], length: piece.place.length)
                if isShown {
                    stillShown.insert(part.id)
                }
                if isShown == (storage.attribute(.markdownHidden, at: place.location, effectiveRange: nil) != nil) {
                    changed.append((place, isShown))
                }
            }
        }
        withMarks = stillShown
        guard !changed.isEmpty else {
            return
        }
        isShowingWhile {
            keepingLine {
                storage.beginEditing()
                changed.forEach { show($0.isShown, at: $0.0, in: storage) }
                storage.endEditing()
                view.settleSoon()
            }
        }
    }

    private func show(_ isShown: Bool, at place: NSRange, in storage: NSTextStorage) {
        if isShown {
            storage.removeAttribute(.markdownHidden, range: place)
        } else {
            storage.addAttribute(.markdownHidden, value: true, range: place)
        }
        // What goes with it: the bullet it takes the place of, and the space after it.
        for (key, isWithMark, beside) in [
            (NSAttributedString.Key.markdownBullet, false, place.location - 1),
            (.markdownWithMark, true, NSMaxRange(place)),
        ] where beside >= 0 && beside < storage.length {
            var range = NSRange()
            guard storage.attribute(key, at: beside, longestEffectiveRange: &range,
                                    in: NSRange(location: 0, length: storage.length)) != nil else {
                continue
            }
            if isShown == isWithMark {
                storage.removeAttribute(.markdownHidden, range: range)
            } else {
                storage.addAttribute(.markdownHidden, value: true, range: range)
            }
        }
    }

    /// Keeps the cursor's line where it is on screen while something above it changes.
    private func keepingLine(_ change: () -> Void) {
        guard let pane = preview?.markdown else {
            change()
            return
        }
        func line() -> CGFloat {
            let place = min(view.selectedRange().location, max(text.length - 1, 0))
            return pane.frame(of: NSRange(location: place, length: 1)).minY
        }
        let before = line(), top = pane.top
        let isSeen = before >= top && before <= top + pane.scrollView.contentView.bounds.height
        change()
        let moved = line() - before
        // Whatever isn't on screen can move as it likes.
        if isSeen, pane.top == top, moved != 0 {
            pane.scroll(to: top + moved)
        }
    }
}

extension MarkdownFilePreview {
    /// Whether some of the file is all in one block that's edited as its code.
    func isInWritten(_ range: Range<Int>) -> Bool {
        let index = parts.part(ofSource: range.lowerBound)
        guard parts.parts.indices.contains(index) else {
            return false
        }
        let written = parts.parts[index].written, start = parts.sources[index]
        return written.whole.contains { number in
            let source = written.sources[number]
            return source.lowerBound + start <= range.lowerBound && range.upperBound <= source.upperBound + start
        }
    }

    /// Shows what the blocks of code and the images that the cursor is in are written with, and hides it around the
    /// others. Returns whether anything changed.
    func showWritten(at cursors: [Int]) -> Bool {
        // Otherwise, the next reading has it.
        guard isCurrent, isUpToDate, let shown else {
            return false
        }
        let changed = parts.parts.indices.filter { index in
            let written = parts.parts[index].written
            let places = cursors.map { $0 - parts.sources[index] }
            return !written.sources.isEmpty && written.around(places) != written.shown
        }
        guard !changed.isEmpty else {
            return false
        }
        let look = look
        for index in changed {
            let part = MarkdownBuilder.part(
                Int32(index), of: shown.preview, look: look, toggled: parts.toggled[index], cursors: cursors
            )
            replace(index ..< index + 1, with: [part], sources: parts.sources)
        }
        return true
    }
}
#endif
