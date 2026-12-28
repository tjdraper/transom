import Foundation

public enum FrameWriter {
    /// Puts a message's length before it, refusing one the other side would refuse.
    public static func frame(_ body: Data, limit: Int = FrameLimit.signedIn) throws -> Data {
        if body.isEmpty {
            throw FramingError.emptyMessage
        }
        if body.count > limit {
            throw FramingError.messageTooLarge(size: body.count, limit: limit)
        }
        var framed = Data(capacity: FrameLimit.lengthSize + body.count)
        withUnsafeBytes(of: UInt32(body.count).bigEndian) { framed.append(contentsOf: $0) }
        framed.append(body)
        return framed
    }
}
