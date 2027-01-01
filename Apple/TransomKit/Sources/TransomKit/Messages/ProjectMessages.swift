import Foundation

/// A folder on the runner's computer.
public struct Project: Codable, Equatable, Sendable, Identifiable {
    private enum CodingKeys: String, CodingKey {
        case id = "projectId"
        case path, name, openedAt, state, notWatched
    }

    public let id: String
    public let path: String
    public let name: String
    public let openedAt: String
    /// `ready`, `missing`, or `needsAccess`.
    public let state: String
    public let notWatched: NotWatched?

    /// One the app remembers, until its runner says how it is.
    public init(id: String, path: String, name: String) {
        self.id = id
        self.path = path
        self.name = name
        openedAt = ""
        state = "ready"
        notWatched = nil
    }
}

/// Why changes in a folder can't be noticed.
public struct NotWatched: Codable, Equatable, Sendable {
    public let reason: String
    public let setting: String?
}

public struct ProjectList: Codable, Equatable, Sendable {
    public let projects: [Project]
}

public struct ProjectReference: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id = "projectId"
    }

    public let id: String?

    public init(id: String?) {
        self.id = id
    }
}

public struct AddedProject: Codable, Equatable, Sendable {
    public let project: Project
}

/// A file with edits that haven't been saved, or with a conflict.
public struct UnsavedDocument: Codable, Equatable, Sendable, Identifiable {
    private enum CodingKeys: String, CodingKey {
        case id = "documentId"
        case path, version, conflicts, scratch
    }

    public let id: String
    public let path: String
    public let version: Version
    public let conflicts: Int
    /// True for one that's in no file.
    public let scratch: Bool?

    public var isScratch: Bool {
        scratch == true
    }
}

public struct OpenedProject: Codable, Equatable, Sendable {
    public let project: Project
    public let unsaved: [UnsavedDocument]
}

public struct UnsavedDocuments: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case projectID = "projectId"
        case documents
    }

    /// Nil for files in no project.
    public let projectID: String?
    public let documents: [UnsavedDocument]
}
