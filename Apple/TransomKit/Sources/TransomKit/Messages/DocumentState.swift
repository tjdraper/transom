/// Numbers a document's texts. Within one document ID, a version always means the same text.
public struct Version: RawRepresentable, Hashable, Comparable, Codable, Sendable, ExpressibleByIntegerLiteral {
    public let rawValue: Int64

    public init(rawValue: Int64) {
        self.rawValue = rawValue
    }

    public init(integerLiteral value: Int64) {
        rawValue = value
    }

    public static func < (lhs: Version, rhs: Version) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Where a change or a conflict's other text came from.
public struct Source: Codable, Equatable, Sendable {
    public let kind: String
    public let name: String?

    public init(kind: String, name: String? = nil) {
        self.kind = kind
        self.name = name
    }
}

/// Lines that two sides changed differently. The document holds one side's text, from `start` up to
/// `end`, and `other` is the other side's.
public struct Conflict: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case conflictID = "conflictId"
        case start, end, other, from
    }

    public let conflictID: String
    public let start: ByteOffset
    public let end: ByteOffset
    public var other: SentText
    public let from: Source

    public init(conflictID: String, start: ByteOffset, end: ByteOffset, other: SentText, from: Source) {
        self.conflictID = conflictID
        self.start = start
        self.end = end
        self.other = other
        self.from = from
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        conflictID = try container.decode(String.self, forKey: .conflictID)
        start = try container.decode(ByteOffset.self, forKey: .start)
        end = try container.decode(ByteOffset.self, forKey: .end)
        other = try container.decodeSentText(forKey: .other)
        from = try container.decode(Source.self, forKey: .from)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(conflictID, forKey: .conflictID)
        try container.encode(start, forKey: .start)
        try container.encode(end, forKey: .end)
        try container.encodeSentText(other, forKey: .other)
        try container.encode(from, forKey: .from)
    }
}

/// Everything about a document but its text.
public struct DocumentState: Codable, Equatable, Sendable {
    public var path: String
    public var file: String
    public var writable: Bool
    public var encoding: String
    public var unsaved: Bool
    public var conflicts: [Conflict]

    /// Whether it's in no file until it's saved as one.
    public var isScratch: Bool {
        file == "scratch"
    }

    public init(
        path: String = "",
        file: String = "",
        writable: Bool = false,
        encoding: String = "",
        unsaved: Bool = false,
        conflicts: [Conflict] = []
    ) {
        self.path = path
        self.file = file
        self.writable = writable
        self.encoding = encoding
        self.unsaved = unsaved
        self.conflicts = conflicts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        file = try container.decode(String.self, forKey: .file)
        writable = try container.decode(Bool.self, forKey: .writable)
        encoding = try container.decode(String.self, forKey: .encoding)
        unsaved = try container.decode(Bool.self, forKey: .unsaved)
        conflicts = try container.decodeIfPresent([Conflict].self, forKey: .conflicts) ?? []
    }
}
