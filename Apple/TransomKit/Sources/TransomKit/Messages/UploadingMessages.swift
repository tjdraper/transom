/// Gives the runner a text it no longer has, in pieces.
public struct DocumentUpload: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case uploadID = "uploadId"
        case text, done, keep, unsaved, conflicts
    }

    public let documentID: String
    public let uploadID: String?
    public let text: String
    public var done: Bool?
    public var keep: Bool?
    public var unsaved: Bool?
    public var conflicts: [Conflict]?
}

/// Has the upload's ID until its last piece, and then what an edit's answer has.
public struct DocumentUploadResult: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case uploadID = "uploadId"
        case version, state, merged
    }

    public let uploadID: String?
    public let version: Version?
    public let state: DocumentState?
    public let merged: Merged?
}
