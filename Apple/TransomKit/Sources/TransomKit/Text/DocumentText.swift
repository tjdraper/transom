import CryptoKit
import CxxStdlib
import Foundation
import TransomCore

/// A document's text, held as the editor holds it. Copying one is copying a pointer, a changed one shares
/// everything the change leaves alone, and the editor shows this very text, so a large file is in memory
/// once.
public struct DocumentText: Sendable {
    // The core never changes a rope once it's made, and counts references to its parts atomically.
    // swiftlint:disable:next nonisolated_unsafe
    public nonisolated(unsafe) let rope: transom.Rope

    public init(_ rope: transom.Rope) {
        self.rope = rope
    }

    public init(_ text: String) {
        rope = transom.Rope.fromText(std.string(text))
    }

    /// Reads a file, and throws when it isn't UTF-8.
    init(contentsOf url: URL) throws {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var rope = transom.Rope()
        var left = Data()
        while let read = try file.read(upToCount: Self.readAtOnce), !read.isEmpty {
            left += read
            let end = left.lastIndex { !UTF8.isContinuation($0) } ?? left.startIndex
            // The last character can go on in what's read next.
            try Self.add(left[..<end], to: &rope)
            left = Data(left[end...])
        }
        try Self.add(left, to: &rope)
        self.rope = rope
    }

    private static let readAtOnce = 1 << 20

    private static func add(_ bytes: Data, to rope: inout transom.Rope) throws {
        guard let text = String(validating: bytes, as: UTF8.self) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let end = rope.endOffset()
        rope = rope.replacing(transom.ByteRange(start: end, end: end), transom.Rope.fromText(std.string(text)))
    }

    /// Where the text ends, counting what hasn't arrived.
    public var end: ByteOffset {
        ByteOffset(Int(rope.byteCount()))
    }

    /// A copy of all of it.
    public var string: String {
        string(from: 0, to: end)
    }

    public func string(from start: ByteOffset, to end: ByteOffset) -> String {
        String(unsafeUninitializedCapacity: (end - start).bytes) { buffer in
            buffer.withMemoryRebound(to: CChar.self) { rope.copyBytes(Self.range(start, end), $0.baseAddress) }
            return (end - start).bytes
        }
    }

    /// The nearest place at or before one that's between two characters' bytes.
    func boundary(_ offset: ByteOffset) -> ByteOffset {
        ByteOffset(Int(rope.boundary(transom.ByteOffset(value: Int64(offset.bytes))).value))
    }

    /// Makes changes to the text. All of them count in the text before any is made.
    public func applying(_ changes: [Change]) throws -> DocumentText {
        var position: ByteOffset = 0
        for change in changes {
            guard change.start >= position, change.end >= change.start, change.end <= end,
                  boundary(change.start) == change.start, boundary(change.end) == change.end else {
                throw BadChanges()
            }
            position = change.end
        }
        // From the last, so the offsets of the ones still to come stay right.
        return DocumentText(changes.reversed().reduce(rope) { rope, change in
            rope.replacing(Self.range(change.start, change.end), transom.Rope.fromText(std.string(change.text)))
        })
    }

    /// The SHA-256 of the text, as the protocol has it.
    func hash() -> String {
        var hasher = SHA256()
        forEachPiece { hasher.update(bufferPointer: $0) }
        return Data(hasher.finalize()).base64EncodedString()
    }

    func write(to url: URL) throws {
        guard FileManager.default.createFile(
            atPath: url.path(percentEncoded: false), contents: nil, attributes: [.posixPermissions: 0o600]
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try forEachPiece { try file.write(contentsOf: $0) }
    }

    private func forEachPiece(_ take: (UnsafeRawBufferPointer) throws -> Void) rethrows {
        try withUnsafeTemporaryAllocation(of: CChar.self, capacity: Self.readAtOnce) { buffer in
            var start: ByteOffset = 0
            while start < end {
                let next = min(start + ByteOffset(Self.readAtOnce), end)
                rope.copyBytes(Self.range(start, next), buffer.baseAddress)
                try take(UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(buffer)[..<(next - start).bytes]))
                start = next
            }
        }
    }

    private static func range(_ start: ByteOffset, _ end: ByteOffset) -> transom.ByteRange {
        transom.ByteRange(
            start: transom.ByteOffset(value: Int64(start.bytes)), end: transom.ByteOffset(value: Int64(end.bytes))
        )
    }
}

extension DocumentText: Equatable {
    public static func == (lhs: DocumentText, rhs: DocumentText) -> Bool {
        lhs.end == rhs.end && transom.Rope.sameStart(lhs.rope, rhs.rope) == lhs.rope.byteCount()
    }
}

extension DocumentText: Codable {
    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

extension DocumentText: ExpressibleByStringLiteral {
    public init(stringLiteral text: String) {
        self.init(text)
    }
}
