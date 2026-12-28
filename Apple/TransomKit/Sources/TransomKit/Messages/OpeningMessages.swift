/// The text a client already shares with the runner.
public struct HeldText: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, hash
    }

    public let documentID: String
    public let version: Version
    public let hash: String
}

/// The parameters of `document/open`.
public struct DocumentOpenRequest: Codable, Equatable, Sendable {
    public let path: String
    public let have: HeldText?

    public init(path: String, have: HeldText? = nil) {
        self.path = path
        self.have = have
    }
}

/// Has the text's start, or the changes since the text the client has.
public struct DocumentOpenResult: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, size, text, from, changes, state
    }

    public let documentID: String
    public let version: Version
    public let size: ByteOffset
    public let text: SentText
    public let from: Version?
    /// With `from`, nil means they're too many to send.
    public let changes: [Change]?
    public let state: DocumentState

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        documentID = try container.decode(String.self, forKey: .documentID)
        version = try container.decode(Version.self, forKey: .version)
        size = try container.decode(ByteOffset.self, forKey: .size)
        text = try container.decodeSentText(forKey: .text)
        from = try container.decodeIfPresent(Version.self, forKey: .from)
        changes = try container.decodeIfPresent([Change].self, forKey: .changes)
        state = try container.decode(DocumentState.self, forKey: .state)
    }
}

/// Asks for part of a version's text, or of a conflict's other text.
public struct DocumentReadRequest: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case conflictID = "conflictId"
        case version, offset, length
    }

    public let documentID: String
    public let version: Version?
    public let conflictID: String?
    public let offset: ByteOffset
    public let length: ByteOffset
}

public struct DocumentReadResult: Codable, Equatable, Sendable {
    public let text: String
    public let size: ByteOffset
}

/// Names a document.
public struct DocumentReference: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
    }

    public let documentID: String

    public init(documentID: String) {
        self.documentID = documentID
    }
}
