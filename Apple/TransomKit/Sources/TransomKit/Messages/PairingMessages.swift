/// What a device says of itself when it pairs.
public struct NewDevice: Codable, Equatable, Sendable {
    public let name: String
    public let kind: String
    public let platform: String

    public init(name: String, kind: String, platform: String) {
        self.name = name
        self.kind = kind
        self.platform = platform
    }
}

/// Pairs the device that sends it.
public struct Pair: Codable, Equatable, Sendable {
    public let token: String
    public let device: NewDevice
    public let publicKey: String

    public init(token: String, device: NewDevice, publicKey: String) {
        self.token = token
        self.device = device
        self.publicKey = publicKey
    }
}

/// Has the ID to sign in with.
public struct PairResult: Codable, Equatable, Sendable {
    public let deviceId: String
}
