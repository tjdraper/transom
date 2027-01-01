/// Writes documents to their files.
public struct DocumentSave: Codable, Equatable, Sendable {
    public let documents: [VersionToSave]
}

/// The text of a document to write to its file.
public struct VersionToSave: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, ifPresent
    }

    public let documentID: String
    public let version: Version
    /// True to leave a file that was deleted as it is, for a save that no person asked for.
    public let ifPresent: Bool?

    public init(_ document: DocumentVersion, ifPresent: Bool = false) {
        documentID = document.documentID
        version = document.version
        self.ifPresent = ifPresent ? true : nil
    }
}

/// How saving one document went.
public struct SavedDocument: Codable, Equatable, Sendable {
    public let state: DocumentState?
    public let error: RunnerError?
}

/// Has the documents in the order they were given.
public struct DocumentSaveResult: Codable, Equatable, Sendable {
    public let documents: [SavedDocument]
}
