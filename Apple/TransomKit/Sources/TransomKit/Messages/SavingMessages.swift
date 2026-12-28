/// Writes documents to their files.
public struct DocumentSave: Codable, Equatable, Sendable {
    public let documents: [DocumentVersion]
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
