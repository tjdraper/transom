/// A file that the `transom` command asks to have shown. The line and column count from 1, as people write
/// them.
public struct OpenRequested: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id = "requestId"
        case path, line, column, untilClosed
    }

    public let id: String
    public let path: String
    public let line: Int64?
    public let column: Int64?
    /// Whether the command goes on only once the file is closed here.
    public let untilClosed: Bool?
}

/// Names one, to take it, or to say that its file is closed.
public struct OpenRequestReference: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id = "requestId"
    }

    public let id: String

    public init(id: String) {
        self.id = id
    }
}
