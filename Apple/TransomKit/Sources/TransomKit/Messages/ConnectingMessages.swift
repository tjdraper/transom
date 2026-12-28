/// Says what's connecting.
public struct ClientInfo: Codable, Equatable, Sendable {
    public let kind: String
    public let version: String
    public let platform: String

    public init(kind: String, version: String, platform: String) {
        self.kind = kind
        self.version = version
        self.platform = platform
    }
}

/// What a runner says of itself once a connection has signed in.
public struct RunnerInfo: Codable, Equatable, Sendable {
    public let name: String
    public let version: String
    public let platform: String

    public init(name: String, version: String, platform: String) {
        self.name = name
        self.version = version
        self.platform = platform
    }
}

/// The first message on a connection.
public struct Hello: Codable, Equatable, Sendable {
    public let `protocol`: ProtocolVersions
    public let features: [String]
    public let client: ClientInfo
    public let interactive: Bool

    public init(protocol versions: ProtocolVersions, features: [String], client: ClientInfo, interactive: Bool) {
        self.protocol = versions
        self.features = features
        self.client = client
        self.interactive = interactive
    }
}

/// Has a nonce to sign in with, or the runner when there's no need to.
public struct HelloResult: Codable, Equatable, Sendable {
    public let `protocol`: ProtocolVersions
    public let features: [String]
    public let signedIn: Bool
    public let nonce: String?
    public let runner: RunnerInfo?
}

/// Proves which device is connecting.
public struct SignIn: Codable, Equatable, Sendable {
    public let deviceId: String
    public let signature: String

    public init(deviceId: String, signature: String) {
        self.deviceId = deviceId
        self.signature = signature
    }
}

public struct SignInResult: Codable, Equatable, Sendable {
    public let runner: RunnerInfo?
}

/// Stops a request.
public struct Cancel: Codable, Equatable, Sendable {
    public let id: Int64

    public init(id: Int64) {
        self.id = id
    }
}
