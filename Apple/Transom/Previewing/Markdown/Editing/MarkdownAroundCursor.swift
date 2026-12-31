#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Marks, fences, and what images are written with, which only show while the cursor is in what they belong to.
extension MarkdownEditing {
    /// Shows what's around the code or the image that the cursor is in.
    func showWritten() {
        isShowingWhile {
            keepingLine {
                guard let preview, preview.showWritten(at: [anchor, cursor]) else {
                    return
                }
                let places = [anchor, cursor].map { preview.parts.place(ofSource: $0, in: text) }.sorted()
                view.setSelectedRange(NSRange(location: places[0], length: places[1] - places[0]))
                // AppKit leaves out the lower edge of a box that grew.
                view.needsDisplay = true
            }
        }
    }

    /// Shows the marks of what the cursor is in, and hides the others.
    func showMarks(_ anchor: Int, _ head: Int) {
        guard let parts = preview?.parts, let storage = view.textStorage else {
            return
        }
        let here = Set([anchor, head].map { source in
            max(parts.sources.partitionPoint { $0 <= source } - 1, 0)
        })
        var changed: [(NSRange, isShown: Bool)] = []
        var stillShown: Set<UUID> = []
        for (index, part) in parts.parts.enumerated() where here.contains(index) || withMarks.contains(part.id) {
            for piece in part.pieces {
                guard let span = piece.span, piece.place.length > 0 else {
                    continue
                }
                let start = parts.sources[index]
                let isShown = transom.MarkdownPreview.showsMark(
                    .init(start: .init(value: Int64(span.lowerBound + start)),
                          end: .init(value: Int64(span.upperBound + start))),
                    .init(value: Int64(anchor)), .init(value: Int64(head))
                )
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
                view.settle()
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
#endif
