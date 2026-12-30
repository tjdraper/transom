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
}
