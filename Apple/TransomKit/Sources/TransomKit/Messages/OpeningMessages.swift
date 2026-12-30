/// The text a client already shares with the runner.
public struct HeldText: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, hash, size
    }

    public let documentID: String
    public let version: Version
    public let hash: String?
    /// Given in place of the hash when only the runner still has the text.
    public let size: ByteOffset?
}

/// The parameters of `document/open`.
public struct DocumentOpenRequest: Codable, Equatable, Sendable {
    public let path: String
    public let have: HeldText?
    /// The most bytes to open without asking a person.
    public let largest: Int?

    public init(path: String, have: HeldText? = nil, largest: Int? = nil) {
        self.path = path
        self.have = have
        self.largest = largest
    }
}

/// Has the text's start, or the changes since the text the client has.
public struct DocumentOpenResult: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, size, lines, text, from, changes, state
    }

    public let documentID: String
    public let version: Version
    public let size: ByteOffset
    public let lines: Int64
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
        lines = try container.decode(Int64.self, forKey: .lines)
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
        case version, offset, line, length
    }

    public let documentID: String
    public let version: Version?
    public let conflictID: String?
    /// Where to start, unless there's a `line`.
    public let offset: ByteOffset?
    public let line: Int64?
    public let length: ByteOffset
}

public struct DocumentReadResult: Codable, Equatable, Sendable {
    public let offset: ByteOffset
    public let line: Int64
    public let text: String
    public let size: ByteOffset

    /// Takes it from an answer as it is. Decoding it as other messages are takes several times as long, and
    /// that's most of what opening a large file takes.
    init(_ answer: JSONValue) throws {
        guard case let .object(members) = answer,
              case let .integer(offset) = members["offset"], case let .integer(line) = members["line"],
              case let .string(text) = members["text"], case let .integer(size) = members["size"] else {
            throw MalformedMessage()
        }
        self.offset = ByteOffset(Int(offset))
        self.line = line
        self.text = text
        self.size = ByteOffset(Int(size))
    }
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
