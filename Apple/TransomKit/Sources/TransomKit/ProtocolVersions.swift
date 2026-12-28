/// The protocol version a program speaks, and the oldest it still understands.
public struct ProtocolVersions: Codable, Equatable, Sendable {
    /// What this build speaks.
    public static let current = ProtocolVersions(version: 1, oldest: 1)

    public let version: Int
    public let oldest: Int

    public init(version: Int, oldest: Int) {
        self.version = version
        self.oldest = oldest
    }

    /// Compares an app's versions with a runner's.
    public static func agreement(app: ProtocolVersions, runner: ProtocolVersions) -> ProtocolAgreement {
        if app.version < runner.oldest {
            return .updateApp
        }
        if runner.version < app.oldest {
            return .updateRunner
        }
        return .compatible
    }
}

/// Whether an app and a runner can work together, or which one has to be updated.
public enum ProtocolAgreement: String, Codable, Sendable {
    case compatible
    case updateApp
    case updateRunner
}
