#if os(macOS)
import TransomKit

/// Where places in a text are once it has been changed.
struct OffsetMap {
    private let changes: [Change]
    // How far each change moves what's after it, with those before it.
    private let shifts: [ByteOffset]

    init(_ changes: [Change]) {
        self.changes = changes
        var shift: ByteOffset = 0
        shifts = changes.map { change in
            shift += ByteOffset(endOf: change.text) - (change.end - change.start)
            return shift
        }
    }

    /// Before what's put in at the place itself, and at the start of what replaced it.
    func before(_ place: ByteOffset) -> ByteOffset {
        let index = firstChange { $0.end >= place }
        guard changes.indices.contains(index), changes[index].start < place else {
            return place + shift(before: index)
        }
        // Its very end is still its end.
        return changes[index].end == place
            ? place + shifts[index] : changes[index].start + shift(before: index)
    }

    /// After what's put in at the place itself, and at the start of what replaced it.
    func after(_ place: ByteOffset) -> ByteOffset {
        let index = firstChange { $0.end > place }
        guard changes.indices.contains(index), changes[index].start < place else {
            return place + shift(before: index)
        }
        return changes[index].start + shift(before: index)
    }

    /// Where a stretch of text ends: without what's put in right after it, and with all of what replaced its end.
    func end(_ place: ByteOffset) -> ByteOffset {
        let index = firstChange { $0.end >= place }
        guard changes.indices.contains(index), changes[index].start < place else {
            return place + shift(before: index)
        }
        return changes[index].end + shifts[index]
    }

    private func shift(before index: Int) -> ByteOffset {
        index > 0 ? shifts[index - 1] : 0
    }

    private func firstChange(where isThere: (Change) -> Bool) -> Int {
        var low = 0
        var high = changes.count
        while low < high {
            let middle = (low + high) / 2
            if isThere(changes[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
#endif
