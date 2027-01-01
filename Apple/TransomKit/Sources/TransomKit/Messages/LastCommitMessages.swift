/// What the last commit has of a file.
public struct CommittedText: Codable, Equatable, Sendable {
    /// One of those in §13 of the spec, such as `committed` or `ignored`.
    public let state: String
    /// Only for a file that's committed.
    public let text: String?
}

/// A followed folder, with the names in it that differ from the last commit.
public struct MarkedFolder: Codable, Equatable, Sendable {
    public let path: String
    /// Files that are others there, and folders with one in them.
    public let changed: [String]
    /// Files that aren't there, and folders whose only differences are such files.
    public let new: [String]

    public init(path: String, changed: [String] = [], new: [String] = []) {
        self.path = path
        self.changed = changed
        self.new = new
    }
}

public struct MarkedFolders: Codable, Equatable, Sendable {
    public let folders: [MarkedFolder]
}
