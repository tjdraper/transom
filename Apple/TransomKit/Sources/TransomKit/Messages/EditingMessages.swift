/// Makes changes to a version's text.
public struct DocumentEdit: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case editID = "editId"
        case version, changes
    }

    public let documentID: String
    public let version: Version
    public let editID: String
    public let changes: [Change]
}

/// Takes a client from its own text to the merged one. `changes` is nil when they're too many to
/// send, and the client reads the version instead.
public struct Merged: Codable, Equatable, Sendable {
    public let version: Version
    public let changes: [Change]?
}

/// Has the version of the client's own text.
public struct DocumentEditResult: Codable, Equatable, Sendable {
    public let version: Version
    public let state: DocumentState
    public let merged: Merged?
}

/// Settles conflicts, with the changes that takes.
public struct ConflictResolution: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case conflictIDs = "conflictIds"
        case version, changes
    }

    public let documentID: String
    public let version: Version
    public let conflictIDs: [String]
    public let changes: [Change]
}

/// Names one text of a document.
public struct DocumentVersion: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version
    }

    public let documentID: String
    public let version: Version
}

/// Saves a document as another file, which is its own from then on. `replace` is the revision of the file
/// there, when a person chose to replace it.
public struct DocumentSaveAs: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, path, replace
    }

    public let documentID: String
    public let version: Version
    public let path: String
    public let replace: String?
}

/// Changes the encoding a file is saved in, or read as.
public struct EncodingChange: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, encoding, reread
    }

    public let documentID: String
    public let version: Version
    public let encoding: String
    public let reread: Bool?

    public init(documentID: String, version: Version, encoding: String, reread: Bool) {
        self.documentID = documentID
        self.version = version
        self.encoding = encoding
        self.reread = reread ? true : nil
    }
}

/// The parameters of `document/changed`, a change someone else made.
public struct DocumentChanged: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case author = "by"
        case from, version, changes, state
    }

    public let documentID: String
    public let from: Version
    public let version: Version
    /// Nil when they're too many to send.
    public let changes: [Change]?
    public let author: Source
    public let state: DocumentState
}
