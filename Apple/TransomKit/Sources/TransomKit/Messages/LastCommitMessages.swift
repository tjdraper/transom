/// What the last commit has of a file.
public struct CommittedText: Codable, Equatable, Sendable {
    /// One of those in §13 of the spec, such as `committed` or `ignored`.
    public let state: String
    /// Only for a file that's committed.
    public let text: String?
}
