import Foundation

/// Carries whole messages to and from a runner.
public protocol MessageTransport: Sendable {
    /// What the runner sends, in order, ending when the connection does. Messages that arrive together
    /// come together.
    var messages: AsyncThrowingStream<[Data], any Error> { get }
    /// Sends messages in the order it's called. A connection that can't send them ends `messages`.
    func send(_ message: Data) throws
    /// Takes messages as large as a signed-in connection's can be.
    func raiseLimit()
    func close()
}

/// Why a runner can't be reached.
public enum ConnectionFailure: Error, Equatable, Sendable {
    case unreachable
    /// Another key than the pinned one answered. Nothing was sent to it.
    case wrongKey
}
