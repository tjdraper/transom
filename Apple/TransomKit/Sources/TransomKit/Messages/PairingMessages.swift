import Foundation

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

/// Proves that a person is at the runner's computer.
public struct Presence: Codable, Equatable, Sendable {
    public let kind: String
    public let password: String?

    public init(kind: String, password: String? = nil) {
        self.kind = kind
        self.password = password
    }
}

/// Opens the window in which a new device can pair. Only something a person chose may send it.
public struct OpenPairing: Codable, Equatable, Sendable {
    public let presence: Presence
    public let byPerson: Bool

    public init(presence: Presence, byPerson: Bool) {
        self.presence = presence
        self.byPerson = byPerson
    }
}

/// Has the code to show.
public struct OpenPairingResult: Codable, Equatable, Sendable {
    public let pairingId: String
    public let code: String
    public let expiresAt: String
}

public struct ClosePairing: Codable, Equatable, Sendable {
    public let pairingId: String

    public init(pairingId: String) {
        self.pairingId = pairingId
    }
}

/// Tells whoever opened the window which device paired.
public struct PairingCompleted: Codable, Equatable, Sendable {
    public let pairingId: String
    public let device: PairedDevice
}

/// A device that's paired with the runner.
public struct PairedDevice: Codable, Equatable, Sendable, Identifiable {
    private enum CodingKeys: String, CodingKey {
        case id = "deviceId"
        case name, kind, platform, pairedAt, lastSeenAt
        case isCurrent = "current"
    }

    public let id: String
    public let name: String
    public let kind: String
    public let platform: String
    public let pairedAt: String
    public let lastSeenAt: String
    /// Whether it's the one asking.
    public let isCurrent: Bool
}

public struct PairedDeviceList: Codable, Equatable, Sendable {
    public let devices: [PairedDevice]
}

/// Takes a device's access away.
public struct RevokeDevice: Codable, Equatable, Sendable {
    public let deviceId: String

    public init(deviceId: String) {
        self.deviceId = deviceId
    }
}

extension Date {
    /// A time as the runner writes it, with or without parts of a second.
    public init(fromRunner text: String) throws {
        self = try (try? Date(text, strategy: .iso8601))
            ?? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}
