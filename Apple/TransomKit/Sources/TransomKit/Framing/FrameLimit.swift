/// The most one message can hold, as §2 of the spec says.
public enum FrameLimit {
    /// On a local or signed-in connection.
    public static let signedIn = 16 << 20
    /// On a TLS connection that hasn't signed in.
    public static let unauthenticated = 64 << 10

    static let lengthSize = 4
}

public enum FramingError: Error, Equatable, Sendable {
    case emptyMessage
    case messageTooLarge(size: Int, limit: Int)
}
