/// Counts bytes of UTF-8, from the start of a text or as a length of one.
public struct ByteOffset: Hashable, Comparable, Codable, Sendable, ExpressibleByIntegerLiteral {
    public let bytes: Int

    public init(_ bytes: Int) {
        self.bytes = bytes
    }

    public init(integerLiteral value: Int) {
        bytes = value
    }

    /// Where the text ends.
    public init(endOf text: String) {
        bytes = text.utf8.count
    }

    public init(from decoder: any Decoder) throws {
        bytes = try decoder.singleValueContainer().decode(Int.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(bytes)
    }

    public static func < (lhs: ByteOffset, rhs: ByteOffset) -> Bool {
        lhs.bytes < rhs.bytes
    }

    public static func + (lhs: ByteOffset, rhs: ByteOffset) -> ByteOffset {
        ByteOffset(lhs.bytes + rhs.bytes)
    }

    public static func - (lhs: ByteOffset, rhs: ByteOffset) -> ByteOffset {
        ByteOffset(lhs.bytes - rhs.bytes)
    }

    public static func += (lhs: inout ByteOffset, rhs: ByteOffset) {
        lhs = lhs + rhs
    }

    public static func -= (lhs: inout ByteOffset, rhs: ByteOffset) {
        lhs = lhs - rhs
    }
}
