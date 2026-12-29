import Foundation

/// A key made for one runner.
public struct DeviceKey: Sendable {
    let publicKey: Data
    let sign: @Sendable (Data) throws -> String

    /// `publicKey` is in its uncompressed X9.63 form, and `sign` returns a signature in base64 DER.
    public init(publicKey: Data, sign: @escaping @Sendable (Data) throws -> String) {
        self.publicKey = publicKey
        self.sign = sign
    }
}

/// What a device keeps of a runner it paired with, besides its own key.
public struct PairedRunner: Codable, Equatable, Sendable {
    public let deviceID: String
    public let keyHash: String
    public let addresses: [String]
    public let name: String

    public init(deviceID: String, keyHash: String, addresses: [String], name: String) {
        self.deviceID = deviceID
        self.keyHash = keyHash
        self.addresses = addresses
        self.name = name
    }
}

public enum Pairing {
    /// Makes this computer one of the runner's devices, and signs in once to check that it worked.
    public static func pair(
        with code: PairingCode, as device: NewDevice, key: DeviceKey, client: ClientInfo,
        over transport: any MessageTransport
    ) async throws -> PairedRunner {
        defer { transport.close() }
        let identity = DeviceIdentity(deviceID: nil, keyHash: code.keyHash, sign: key.sign)
        let session = RunnerSession(options: SessionOptions(
            client: client, interactive: true, identity: identity, newID: { UUID().uuidString }
        ))
        session.connected()
        // The session forgets what was asked of it before it's greeted only if the connection is lost.
        try session.request("pairing/pair", params: Pair(
            token: code.token, device: device, publicKey: key.publicKey.base64EncodedString()
        ))
        try send(session, over: transport)
        for try await messages in transport.messages {
            for message in messages {
                try session.receive(Envelope(body: message))
            }
            if let refusal = session.received().compactMap(\.error).first {
                throw refusal
            }
            if session.agreement == .updateApp || session.agreement == .updateRunner {
                throw PairingFailure.versionsTooFarApart
            }
            if session.isReady, let deviceID = identity.deviceID {
                return PairedRunner(
                    deviceID: deviceID, keyHash: code.keyHash, addresses: code.addresses,
                    name: session.runner?.name ?? code.name
                )
            }
            try send(session, over: transport)
        }
        throw ConnectionFailure.unreachable
    }

    private static func send(_ session: RunnerSession, over transport: any MessageTransport) throws {
        while let envelope = try session.next() {
            try transport.send(envelope.encoded())
        }
    }
}

public enum PairingFailure: Error, Equatable, Sendable {
    case versionsTooFarApart
}
