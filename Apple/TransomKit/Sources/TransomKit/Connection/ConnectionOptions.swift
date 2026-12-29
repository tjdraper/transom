import Foundation

/// How this computer signs in to a runner it's paired with.
public struct PairedIdentity: Sendable {
    public let deviceID: String
    public let keyHash: String
    let sign: @Sendable (Data) throws -> String

    /// `sign` returns a signature in base64 DER.
    public init(deviceID: String, keyHash: String, sign: @escaping @Sendable (Data) throws -> String) {
        self.deviceID = deviceID
        self.keyHash = keyHash
        self.sign = sign
    }
}

/// How long a client waits before it tries to connect again.
public enum RetryPolicy: Sendable {
    /// Only when `RunnerClient.retry()` is called.
    case whenTold
    case doubling(from: Duration, upTo: Duration)

    func delay(afterFailures failures: Int) -> Duration? {
        switch self {
        case .whenTold: nil
        case let .doubling(first, longest): min(first * (1 << min(failures - 1, 20)), longest)
        }
    }
}
