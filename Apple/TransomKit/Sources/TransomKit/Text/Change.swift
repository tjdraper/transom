/// The changes don't fit the text they're made to.
public struct BadChanges: Error, Equatable, Sendable {}

/// Replaces the bytes from `start` up to `end`.
public struct Change: Codable, Equatable, Sendable {
    public var start: ByteOffset
    public var end: ByteOffset
    public var text: String

    public init(start: ByteOffset, end: ByteOffset, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }

    /// Makes changes to text. All of them count in the text before any is made.
    public static func apply(_ changes: [Change], to text: String) throws -> String {
        let source = Array(text.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(source.count)
        var position = 0
        for change in changes {
            let start = change.start.bytes
            let end = change.end.bytes
            guard start >= position, end >= start, end <= source.count,
                  isBoundary(source, start), isBoundary(source, end) else {
                throw BadChanges()
            }
            result.append(contentsOf: source[position ..< start])
            result.append(contentsOf: change.text.utf8)
            position = end
        }
        result.append(contentsOf: source[position...])
        guard let text = String(validating: result, as: UTF8.self) else {
            throw BadChanges()
        }
        return text
    }

    private static func isBoundary(_ text: [UInt8], _ offset: Int) -> Bool {
        offset == text.count || !UTF8.isContinuation(text[offset])
    }
}
