import Foundation

/// A paired device's ID, the runner's key it pinned, and its own key.
public final class DeviceIdentity {
    /// Nil while the device is still pairing. The session sets it once the runner gives one.
    public var deviceID: String?
    public let keyHash: String
    let sign: (Data) throws -> String

    public init(deviceID: String?, keyHash: String, sign: @escaping (Data) throws -> String) {
        self.deviceID = deviceID
        self.keyHash = keyHash
        self.sign = sign
    }
}

/// What a session says of itself, and where it gets random IDs.
public struct SessionOptions {
    let client: ClientInfo
    let interactive: Bool
    /// Nil on the Unix socket.
    let identity: DeviceIdentity?
    let newID: () -> String

    public init(
        client: ClientInfo,
        interactive: Bool,
        identity: DeviceIdentity? = nil,
        newID: @escaping () -> String
    ) {
        self.client = client
        self.interactive = interactive
        self.identity = identity
        self.newID = newID
    }
}

/// The runner answered in a way that means the conversation can't go on.
public enum SessionError: Error, Equatable, Sendable {
    case answerWithoutResult
    case savedCountMismatch(sent: Int, answered: Int)
    case emptyPiece
}

extension Envelope {
    func answer<Result: Decodable>(as type: Result.Type) throws -> Result {
        if let error {
            throw error
        }
        guard let result else {
            throw SessionError.answerWithoutResult
        }
        return try result.decode(as: type)
    }
}
