import Foundation

/// When a file was last written to, exactly as its disk has it, which `Date` can't hold.
public struct FileTime: Codable, Equatable, Sendable {
    public let seconds: Int
    public let nanoseconds: Int

    public init(seconds: Int, nanoseconds: Int) {
        self.seconds = seconds
        self.nanoseconds = nanoseconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let parts = text.dropLast(text.hasSuffix("Z") ? 1 : 0).split(separator: ".", maxSplits: 1)
        guard text.hasSuffix("Z"), let whole = parts.first,
              let date = try? Date("\(whole)Z", strategy: .iso8601),
              let fraction = Int((parts.count > 1 ? String(parts[1]) : "0").padding(
                  toLength: 9, withPad: "0", startingAt: 0
              )) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "That isn't a time in UTC.")
        }
        seconds = Int(date.timeIntervalSince1970)
        nanoseconds = fraction
    }

    public func encode(to encoder: any Encoder) throws {
        let whole = Date(timeIntervalSince1970: TimeInterval(seconds)).formatted(.iso8601)
        let digits = String(nanoseconds)
        let fraction = "." + String(repeating: "0", count: 9 - digits.count) + digits
        var container = encoder.singleValueContainer()
        try container.encode(nanoseconds == 0 ? whole : whole.dropLast() + fraction + "Z")
    }
}

/// What a client needs to copy one thing. A link is itself, and not what it leads to.
public struct FileDetails: Codable, Equatable, Sendable {
    /// Its name in the folder that was looked at.
    public let name: String?
    /// `file`, `folder`, `link`, or `other`.
    public let kind: String
    public let revision: String?
    public let size: Int?
    public let modifiedAt: FileTime?
    public let executable: Bool?
    public let target: String?
    /// True when its name, or its target, can't be sent exactly.
    public let unusable: Bool?
    public let error: RunnerError?
    /// Whether it's a file with unsaved edits, or a folder with one in it. Only what was asked for says so.
    public let unsaved: Bool?
    /// What's in a folder that was asked for.
    public let entries: [FileDetails]?

    public init(
        name: String? = nil, kind: String, revision: String? = nil, size: Int? = nil, modifiedAt: FileTime? = nil,
        executable: Bool? = nil, target: String? = nil, error: RunnerError? = nil, entries: [FileDetails]? = nil
    ) {
        self.name = name
        self.kind = kind
        self.revision = revision
        self.size = size
        self.modifiedAt = modifiedAt
        self.executable = executable
        self.target = target
        self.error = error
        self.entries = entries
        unusable = nil
        unsaved = nil
    }
}

public struct FilePut: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case path, size, modifiedAt, executable, replace, permanently
        case uploadID = "uploadId"
        case groupID = "groupId"
    }

    public let uploadID: String
    public let path: String
    public let size: Int
    public let modifiedAt: FileTime?
    public let executable: Bool?
    public let replace: String?
    public let permanently: Bool?
    public let groupID: String?

    public init(
        uploadID: String, path: String, size: Int, modifiedAt: FileTime?, isExecutable: Bool, placement: Placement
    ) {
        self.uploadID = uploadID
        self.path = path
        self.size = size
        self.modifiedAt = modifiedAt
        executable = isExecutable ? true : nil
        replace = placement.replace
        permanently = placement.permanently ? true : nil
        groupID = placement.groupID
    }
}

/// Copies what's on the runner's disk to another place on it.
public struct FileDuplication: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case source = "from"
        case destination = "to"
        case replace, permanently
        case groupID = "groupId"
    }

    public let source: String
    public let destination: String
    public let replace: String?
    public let permanently: Bool?
    public let groupID: String?

    public init(from source: String, to destination: String, placement: Placement = Placement()) {
        self.source = source
        self.destination = destination
        replace = placement.replace
        permanently = placement.permanently ? true : nil
        groupID = placement.groupID
    }
}

/// Takes back everything that was copied with one group ID.
public struct AddingUndo: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case groupID = "groupId"
        case permanently
    }

    public let groupID: String
    public let permanently: Bool?

    public init(groupID: String, permanently: Bool) {
        self.groupID = groupID
        self.permanently = permanently ? true : nil
    }
}

/// Part of a file's bytes, with the size of all of it.
public struct FilePiece: Equatable, Sendable {
    public let data: Data
    public let size: Int
    public let revision: String

    public init(data: Data, size: Int, revision: String) {
        self.data = data
        self.size = size
        self.revision = revision
    }
}
