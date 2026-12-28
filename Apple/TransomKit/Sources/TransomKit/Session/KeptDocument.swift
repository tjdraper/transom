import Foundation

/// A text that the client and the runner both have.
public struct SharedText: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case documentID = "documentId"
        case version, text, state
    }

    public internal(set) var documentID = ""
    public internal(set) var version: Version = 0
    public internal(set) var text = ""
    public internal(set) var state = DocumentState()
}

/// An edit that was sent, and hasn't been answered.
public struct WaitingEdit: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case editID = "editId"
        case changes
    }

    public let editID: String
    public let changes: [Change]
}

/// A document with something typed that the runner hasn't answered.
public struct KeptDocument: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case path, shared, waiting, typed
    }

    public let path: String
    public let shared: SharedText
    public let waiting: WaitingEdit?
    public let typed: [Change]

    init(path: String, shared: SharedText, waiting: WaitingEdit?, typed: [Change]) {
        self.path = path
        self.shared = shared
        self.waiting = waiting
        self.typed = typed
    }

    /// Refuses edits that don't fit their text.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        shared = try container.decode(SharedText.self, forKey: .shared)
        waiting = try container.decodeIfPresent(WaitingEdit.self, forKey: .waiting)
        typed = try container.decodeIfPresent([Change].self, forKey: .typed) ?? []
        _ = try text()
    }

    /// The shared text with everything typed since.
    func text() throws -> String {
        let sent = try Change.apply(waiting?.changes ?? [], to: shared.text)
        return try Change.apply(typed, to: sent)
    }

    /// Writes what `RunnerSession.kept()` returned.
    public static func data(for documents: [KeptDocument]) throws -> Data {
        try JSONEncoder().encode(documents)
    }

    /// Reads it back.
    public static func documents(from data: Data) throws -> [KeptDocument] {
        try JSONDecoder().decode([KeptDocument].self, from: data)
    }
}
