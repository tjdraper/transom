/// Changes many files, or none of them. Sent again with the same `groupID`, it's made only once.
public struct ChangeTogether: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case groupID = "groupId"
        case files, save
    }

    public let groupID: String
    public let files: [FileChanges]
    public let save: Bool

    public init(groupID: String, files: [FileChanges], save: Bool) {
        self.groupID = groupID
        self.files = files
        self.save = save
    }
}

/// One file's changes, and the text they're made to, as a search gave it.
public struct FileChanges: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case path, version, revision, changes
    }

    public let path: String
    public let documentID: String?
    public let version: Version?
    public let revision: String?
    public let changes: [Change]

    /// Changes made to the text that `found` was found in.
    public init(to found: FoundText, _ changes: [Change]) {
        path = found.path
        documentID = found.documentID
        version = found.version
        revision = found.revision
        self.changes = changes
    }
}

/// How changing one of many files went.
public struct ChangedFile: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case path, version, error
    }

    public let path: String
    public let documentID: String
    public let version: Version
    /// Why it was changed and couldn't be saved.
    public let error: RunnerError?

    public init(path: String, documentID: String, version: Version, error: RunnerError? = nil) {
        self.path = path
        self.documentID = documentID
        self.version = version
        self.error = error
    }
}

/// Has the files in the order they were given.
public struct ChangedTogether: Codable, Equatable, Sendable {
    public let files: [ChangedFile]

    public init(files: [ChangedFile]) {
        self.files = files
    }
}

public struct ChangeGroup: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case groupID = "groupId"
    }

    public let groupID: String

    public init(groupID: String) {
        self.groupID = groupID
    }
}

extension RunnerError {
    /// The files that aren't as they were, when that's why nothing was changed.
    public var outdatedPaths: [String] {
        guard code == .outOfDate, case let .object(members) = data, let paths = members["paths"] else {
            return []
        }
        return (try? paths.decode(as: [String].self)) ?? []
    }
}
