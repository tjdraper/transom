extension Change {
    /// Joins two lists of changes into one that does the same, where `next` counts in the text that
    /// `first` makes. Both have to fit their texts.
    public static func compose(_ first: [Change], _ next: [Change]) -> [Change] {
        // From the last, so the offsets of the ones still to come stay right.
        next.reversed().reduce(first) { composed, change in
            ChangeComposition(next: change).composed(with: composed)
        }
    }
}

private struct ChangeComposition {
    let next: Change
    private var merged: Change
    private var before: [Change] = []
    private var after: [Change] = []
    private var shift: ByteOffset = 0
    private var touched = false

    init(next: Change) {
        self.next = next
        merged = next
    }

    func composed(with changes: [Change]) -> [Change] {
        var composition = self
        for change in changes {
            composition.add(change)
        }
        return composition.result()
    }

    private mutating func add(_ change: Change) {
        let start = change.start + shift
        let end = start + ByteOffset(endOf: change.text)
        let grown = shift + ByteOffset(endOf: change.text) - (change.end - change.start)
        if end < next.start {
            before.append(change)
        } else if start > next.end {
            after.append(change)
            return
        } else {
            merge(change, from: start, upTo: end)
        }
        shift = grown
    }

    private mutating func merge(_ change: Change, from start: ByteOffset, upTo end: ByteOffset) {
        if !touched {
            touched = true
            merged.start = min(next.start - shift, change.start)
            if next.start > start {
                let kept = Substring(change.text.utf8.prefix((next.start - start).bytes))
                merged.text = String(kept) + merged.text
            }
        }
        if next.end < end {
            merged.text += String(Substring(change.text.utf8.dropFirst((next.end - start).bytes)))
        }
        // Counted in the first text, with what `next` covers past the end of this change.
        merged.end = change.end + max(0, next.end - end)
    }

    private func result() -> [Change] {
        var joined = merged
        if !touched {
            joined.start -= shift
            joined.end -= shift
        }
        let isNothing = joined.start == joined.end && joined.text.utf8.isEmpty
        return before + (isNothing ? [] : [joined]) + after
    }
}
