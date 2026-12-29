/// How a runner is set up.
public struct RunnerStatus: Codable, Equatable, Sendable {
    public let runner: RunnerInfo
    public let home: String
    public let hasTrash: Bool
}

/// Why the runner is about to close a connection.
struct Closing: Codable {
    let reason: String
}

/// For a request with no parameters, or an answer with nothing in it.
public struct Nothing: Codable, Equatable, Sendable {
    public init() {}
}
