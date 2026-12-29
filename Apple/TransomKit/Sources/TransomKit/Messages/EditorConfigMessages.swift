/// One `.editorconfig`, which the core parses.
public struct EditorConfigFile: Codable, Equatable, Sendable {
    public let path: String
    public let text: String
}

/// Those that apply to a file, nearest first.
public struct EditorConfigFiles: Codable, Equatable, Sendable {
    public let files: [EditorConfigFile]
}
