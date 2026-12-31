/// How a runner is set up.
public struct RunnerStatus: Codable, Equatable, Sendable {
    public let runner: RunnerInfo
    /// Empty when the runner can't read its own key.
    public let keyHash: String
    public let home: String
    /// How the runner checks that a person is there: `system`, `accountPassword`, or `pairingPassword`.
    public let presence: String
    public let listeners: [Listener]
    public let hasTrash: Bool
}

/// An address the runner listens on, or can't.
public struct Listener: Codable, Equatable, Sendable {
    public let address: String
    /// `listening` or `failed`.
    public let state: String
    /// A sentence to show when it failed.
    public let reason: String?

    public var isListening: Bool {
        state == "listening"
    }
}

/// Replaces the addresses the runner listens on. Only something a person chose may send it.
public struct SetListeners: Codable, Equatable, Sendable {
    public let addresses: [String]
    public let byPerson: Bool

    public init(addresses: [String], byPerson: Bool) {
        self.addresses = addresses
        self.byPerson = byPerson
    }
}

/// Why the runner is about to close a connection.
struct Closing: Codable {
    let reason: String
}

/// For a request with no parameters, or an answer with nothing in it.
public struct Nothing: Codable, Equatable, Sendable {
    public init() {}
}
