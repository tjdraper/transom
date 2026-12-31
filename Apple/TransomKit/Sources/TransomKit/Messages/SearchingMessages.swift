/// Finds a project's files by name. An empty `query` gives the ones opened most recently.
public struct FileSearch: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case projectID = "projectId"
        case query, limit, includeIgnored
    }

    public let projectID: String
    public let query: String
    public let limit: Int
    public let includeIgnored: Bool

    public init(projectID: String, query: String, limit: Int, includeIgnored: Bool = false) {
        self.projectID = projectID
        self.query = query
        self.limit = limit
        self.includeIgnored = includeIgnored
    }
}

public struct FoundPath: Codable, Equatable, Sendable {
    public struct Part: Codable, Equatable, Sendable {
        public let start: ByteOffset
        public let end: ByteOffset

        public init(start: ByteOffset, end: ByteOffset) {
            self.start = start
            self.end = end
        }
    }

    public let path: String
    /// The parts of the path that were typed.
    public let matched: [Part]

    public init(path: String, matched: [Part] = []) {
        self.path = path
        self.matched = matched
    }
}

/// Has the best match first.
public struct FileSearchResult: Codable, Equatable, Sendable {
    public let files: [FoundPath]
}

/// Finds text in a project's files, with unsaved edits in place of what's on disk.
public struct TextSearch: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case projectID = "projectId"
        case query, matchCase, wholeWords, regex, include, exclude, includeIgnored, limit, replacement
    }

    /// The most matches a runner finds at once.
    public static let largestLimit = 10_000

    public var projectID: String
    public var query: String
    public var matchCase = false
    public var wholeWords = false
    public var regex = false
    /// Patterns as `.gitignore` writes them, as `exclude` has too.
    public var include: [String] = []
    public var exclude: [String] = []
    public var includeIgnored = false
    public var limit = largestLimit
    /// What the matches would become, when replacing.
    public var replacement: String?

    public init(projectID: String, query: String) {
        self.projectID = projectID
        self.query = query
    }
}

public struct TextMatch: Codable, Equatable, Sendable {
    public let start: ByteOffset
    public let end: ByteOffset
    /// Counted from 0.
    public let line: Int64
    /// Where `text` starts, which is a long line's own start only when the match is near it.
    public let lineStart: ByteOffset
    public let text: String
    public let replacement: String?

    public init(
        start: ByteOffset, end: ByteOffset, line: Int64, lineStart: ByteOffset, text: String,
        replacement: String? = nil
    ) {
        self.start = start
        self.end = end
        self.line = line
        self.lineStart = lineStart
        self.text = text
        self.replacement = replacement
    }
}

/// Some of a file's matches, and which text they were found in: a version of its document, or a revision of the
/// file when it has none.
public struct FoundText: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case path, revision, version, matches
    }

    public let path: String
    public let revision: String?
    public let documentID: String?
    public let version: Version?
    public let matches: [TextMatch]

    public init(
        path: String, revision: String? = nil, documentID: String? = nil, version: Version? = nil,
        matches: [TextMatch]
    ) {
        self.path = path
        self.revision = revision
        self.documentID = documentID
        self.version = version
        self.matches = matches
    }
}

/// The parameters of `search/found`, where `id` is the request's.
struct SearchFound: Codable {
    let id: Int64
    let files: [FoundText]
}

/// What a search came to. `limited` says that there was more to find.
public struct TextSearchResult: Codable, Equatable, Sendable {
    public let files: Int
    public let matches: Int
    public let limited: Bool

    public init(files: Int, matches: Int, limited: Bool) {
        self.files = files
        self.matches = matches
        self.limited = limited
    }
}
