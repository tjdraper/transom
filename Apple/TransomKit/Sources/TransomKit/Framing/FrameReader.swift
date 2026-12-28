import Foundation

/// Takes bytes as they arrive, and gives whole messages. A refused length means the connection has
/// to close, so every later call throws the same error.
public final class FrameReader {
    /// Applies to the messages that haven't been taken yet, so it can be raised after signing in.
    public var limit: Int

    private var buffer: [UInt8] = []
    private var consumed = 0
    private var failure: FramingError?

    public init(limit: Int) {
        self.limit = limit
    }

    public func append(_ data: Data) {
        buffer.removeFirst(consumed)
        consumed = 0
        buffer.append(contentsOf: data)
    }

    /// The next message, or nil until all of it has arrived.
    public func next() throws -> Data? {
        if let failure {
            throw failure
        }
        let bodyStart = consumed + FrameLimit.lengthSize
        guard buffer.count >= bodyStart else {
            return nil
        }
        let size = buffer[consumed ..< bodyStart].reduce(0) { $0 << 8 | Int($1) }
        // Checked before the body is here, so a stranger can't make this hold much.
        if size == 0 {
            throw refuse(.emptyMessage)
        }
        if size > limit {
            throw refuse(.messageTooLarge(size: size, limit: limit))
        }
        guard buffer.count - bodyStart >= size else {
            return nil
        }
        consumed = bodyStart + size
        return Data(buffer[bodyStart ..< consumed])
    }

    private func refuse(_ error: FramingError) -> FramingError {
        failure = error
        buffer = []
        consumed = 0
        return error
    }
}
