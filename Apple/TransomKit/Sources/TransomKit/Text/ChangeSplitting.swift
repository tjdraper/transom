/// Cuts off as many changes as one message holds.
enum ChangeSplitting {
    // Leaves room for the rest of the message.
    static let editWeightLimit = FrameLimit.signedIn - 1 << 20
    static let changeWeight = 96
    // JSON can write one byte as six, such as \u0000.
    static let byteWeight = 6

    /// The changes in `rest` are made to the text that the ones in `first` make.
    static func split(_ changes: [Change], limit: Int) -> (first: [Change], rest: [Change]) {
        var first: [Change] = []
        var room = limit
        var shift: ByteOffset = 0
        for (index, change) in changes.enumerated() {
            let fits = (room - changeWeight) / byteWeight
            let size = change.text.utf8.count
            if size <= fits {
                first.append(change)
                room -= changeWeight + size * byteWeight
                shift += ByteOffset(size) - (change.end - change.start)
                continue
            }
            var rest: [Change] = []
            var later = index
            let text = Array(change.text.utf8)
            var end = max(fits, 0)
            while end > 0, UTF8.isContinuation(text[end]) {
                end -= 1
            }
            if end > 0 {
                let head = String(Substring(change.text.utf8.prefix(end)))
                let tail = String(Substring(change.text.utf8.dropFirst(end)))
                first.append(Change(start: change.start, end: change.end, text: head))
                let start = change.start + shift + ByteOffset(end)
                rest.append(Change(start: start, end: start, text: tail))
                shift += ByteOffset(end) - (change.end - change.start)
                later += 1
            }
            rest += changes[later...].map { Change(start: $0.start + shift, end: $0.end + shift, text: $0.text) }
            return (first, rest)
        }
        return (first, [])
    }
}
