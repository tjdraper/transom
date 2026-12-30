/// Names a file or a folder.
public struct PathReference: Codable, Equatable, Sendable {
    public let path: String

    public init(path: String) {
        self.path = path
    }
}

public struct PathList: Codable, Equatable, Sendable {
    public let paths: [String]

    public init(paths: [String]) {
        self.paths = paths
    }
}

/// Asks what's in folders. One that's been listed before gives the revision it had.
public struct FolderListRequest: Codable, Equatable, Sendable {
    public struct Known: Codable, Equatable, Sendable {
        public let path: String
        public let revision: String?

        public init(path: String, revision: String? = nil) {
            self.path = path
            self.revision = revision
        }
    }

    public let folders: [Known]
    public let follow: Bool?

    public init(folders: [Known], follow: Bool) {
        self.folders = folders
        self.follow = follow ? true : nil
    }
}

/// One thing in a folder.
public struct FolderEntry: Codable, Equatable, Sendable {
    public let name: String
    /// `file`, `folder`, or `other`.
    public let kind: String
    public let ignored: Bool
    public let link: Bool?
    /// True when its name can't be sent exactly, so it can be shown and not opened.
    public let unusable: Bool?

    public init(name: String, kind: String, ignored: Bool = false, link: Bool? = nil, unusable: Bool? = nil) {
        self.name = name
        self.kind = kind
        self.ignored = ignored
        self.link = link
        self.unusable = unusable
    }
}

/// What's in one folder.
public struct ListedFolder: Codable, Equatable, Sendable {
    public let path: String
    public let revision: String?
    /// Nil when it hasn't changed, or can't be listed.
    public let entries: [FolderEntry]?
    public let unchanged: Bool?
    public let notWatched: NotWatched?
    public let error: RunnerError?
}

public struct FolderList: Codable, Equatable, Sendable {
    public let folders: [ListedFolder]
}

/// What a request that adds something says about what's there already, and about undoing it.
public struct Placement: Equatable, Sendable {
    /// The revision of what may be replaced.
    public let replace: String?
    /// Whether that's gone for good, and not in the trash.
    public let permanently: Bool
    /// The same for everything that's undone together.
    public let groupID: String?

    public init(replace: String? = nil, permanently: Bool = false, groupID: String? = nil) {
        self.replace = replace
        self.permanently = permanently
        self.groupID = groupID
    }
}

public struct FileCreation: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case path, kind, target, replace, permanently
        case groupID = "groupId"
    }

    public let path: String
    public let kind: String
    public let target: String?
    public let replace: String?
    public let permanently: Bool?
    public let groupID: String?

    public init(path: String, isFolder: Bool, placement: Placement = Placement()) {
        self.init(path: path, kind: isFolder ? "folder" : "file", target: nil, placement: placement)
    }

    /// Makes a link, whose target is kept as it's given.
    public init(path: String, linkTo target: String, placement: Placement) {
        self.init(path: path, kind: "link", target: target, placement: placement)
    }

    private init(path: String, kind: String, target: String?, placement: Placement) {
        self.path = path
        self.kind = kind
        self.target = target
        replace = placement.replace
        permanently = placement.permanently ? true : nil
        groupID = placement.groupID
    }
}

/// Moves or renames a file.
public struct FileMove: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case source = "from"
        case destination = "to"
    }

    public let source: String
    public let destination: String

    public init(from source: String, to destination: String) {
        self.source = source
        self.destination = destination
    }
}

public struct FileDeletion: Codable, Equatable, Sendable {
    public let paths: [String]
    public let permanently: Bool?

    public init(paths: [String], permanently: Bool) {
        self.paths = paths
        self.permanently = permanently ? true : nil
    }
}

public struct FileOutcomes: Codable, Equatable, Sendable {
    public struct Outcome: Codable, Equatable, Sendable {
        public let path: String
        public let error: RunnerError?
    }

    public let files: [Outcome]
}
