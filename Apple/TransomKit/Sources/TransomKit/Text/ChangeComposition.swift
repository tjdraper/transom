extension Change {
    /// How much longer changes make a text.
    static func growth(_ changes: [Change]) -> ByteOffset {
        changes.reduce(0) { $0 + ByteOffset(endOf: $1.text) - ($1.end - $1.start) }
    }

    /// Joins two lists of changes into one that does the same, where `next` counts in the text that
    /// `first` makes. Both have to fit their texts.
    public static func compose(_ first: [Change], _ next: [Change]) -> [Change] {
        guard !first.isEmpty else {
            return next
        }
        guard !next.isEmpty else {
            return first
        }
        var composition = ChangeComposition(first: first)
        for change in next {
            composition.make(change)
        }
        return composition.result()
    }

    /// The same, for changes that each count in the text the ones before them made.
    public static func composeInOrder(_ changes: [Change]) -> [Change] {
        var composed: [Change] = []
        // Those that go down through the text, which most commands make, are already one list. Only where
        // they start over is there anything to join.
        var run: [Change] = []
        var runEnd: ByteOffset = 0
        var shift: ByteOffset = 0
        for change in changes {
            if change.start < runEnd {
                composed = compose(composed, run)
                run = []
                shift = 0
            }
            run.append(Change(start: change.start - shift, end: change.end - shift, text: change.text))
            shift += ByteOffset(endOf: change.text) - (change.end - change.start)
            runEnd = change.start + ByteOffset(endOf: change.text)
        }
        return compose(composed, run)
    }
}

/// Goes through both lists once, side by side, in the text between them.
private struct ChangeComposition {
    /// What `first` put in the middle text, whose bytes aren't in the text before it.
    private struct Inserted {
        let text: [UInt8]
        var taken = 0

        var left: Int { text.count - taken }

        mutating func take(_ count: Int) -> ArraySlice<UInt8> {
            defer { taken += count }
            return text[taken ..< taken + count]
        }
    }

    private var waiting: ArraySlice<Change>
    private var inserted = Inserted(text: [])
    /// How far it has come in the middle text, and in the one before it.
    private var middle = 0
    private var before = 0

    private var changes: [Change] = []
    private var start = 0
    private var text: [UInt8] = []

    init(first: [Change]) {
        waiting = first[...]
    }

    mutating func make(_ change: Change) {
        advance(to: change.start.bytes, isKeeping: true)
        text.append(contentsOf: change.text.utf8)
        advance(to: change.end.bytes, isKeeping: false)
    }

    mutating func result() -> [Change] {
        advance(to: .max, isKeeping: true)
        finishChange()
        return changes
    }

    private mutating func advance(to end: Int, isKeeping: Bool) {
        while middle < end {
            if inserted.left > 0 {
                let taken = inserted.take(min(inserted.left, end - middle))
                middle += taken.count
                if isKeeping {
                    text.append(contentsOf: taken)
                }
                continue
            }
            let untouched = waiting.first.map { $0.start.bytes - before } ?? .max
            if untouched > 0 {
                if untouched == .max, end == .max {
                    return
                }
                let count = min(untouched, end - middle)
                if isKeeping {
                    finishChange()
                }
                before += count
                middle += count
                if isKeeping {
                    start = before
                }
                continue
            }
            let change = waiting.removeFirst()
            before = change.end.bytes
            inserted = Inserted(text: Array(change.text.utf8))
        }
    }

    /// Everything since `start` is one change, since nothing between is as it was.
    private mutating func finishChange() {
        if before > start || !text.isEmpty {
            // Both lists only cut between characters, so there's nothing in it that isn't text.
            // swiftlint:disable:next optional_data_string_conversion
            let written = String(decoding: text, as: UTF8.self)
            changes.append(Change(start: ByteOffset(start), end: ByteOffset(before), text: written))
        }
        start = before
        text = []
    }
}
