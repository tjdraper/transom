#if os(macOS)
import Foundation
import TransomKit

/// Says what went wrong in words for a person. A runner's own message is one plain sentence.
enum FailureText {
    /// Whether a runner was asked for something it has never heard of.
    static func isRunnerTooOld(_ error: any Error) -> Bool {
        (error as? RunnerError)?.code == .methodNotFound
    }

    static func text(for error: any Error, on runner: Runner?) -> String {
        isRunnerTooOld(error) ? tooOld(runner) : text(for: error)
    }

    static func text(for error: any Error) -> String {
        switch error {
        case let error as RunnerError: text(for: error)
        case is NotConnected: String(localized: "The runner can’t be reached right now.")
        case ConnectionFailure.wrongKey:
            String(localized: "Another computer answered at that address, or the runner has a new key.")
        case ConnectionFailure.unreachable:
            String(localized: "The runner can’t be reached. Check that this Mac is on a network that reaches it.")
        case PairingFailure.versionsTooFarApart:
            String(localized: "The runner and this copy of Transom are too far apart in version. Update the older one.")
        case is BadPairingCode: String(localized: "That isn’t a whole pairing code.")
        case KeychainFailure.unsignedCopy:
            String(localized: """
            This copy of Transom isn’t signed with a team’s certificate, so it can’t keep a runner’s key.
            """)
        case KeychainFailure.secureEnclaveUnavailable:
            String(localized: "This Mac has no Secure Enclave to make a key in.")
        case KeychainFailure.refused: String(localized: "The keychain couldn’t be used.")
        default: error.localizedDescription
        }
    }

    private static func tooOld(_ runner: Runner?) -> String {
        guard let runner else {
            return String(localized: "The runner is older than this copy of Transom, and doesn’t know how to do this.")
        }
        if runner.isThisMac {
            return String(localized: """
            This Mac’s runner is older than this copy of Transom, and doesn’t know how to do this. Quit the older \
            runner, and start the one in this copy.
            """)
        }
        return String(localized: """
        The runner on \(runner.name) is older than this copy of Transom, and doesn’t know how to do this. Update \
        Transom on that computer.
        """)
    }

    private static func text(for error: RunnerError) -> String {
        if isRunnerTooOld(error) {
            return tooOld(nil)
        }
        if error.code == .unreadable, let data = error.data, data["reason"] == "needsAccess" {
            let folder = data["folder"] ?? ""
            let setting = data["setting"] ?? ""
            return String(localized: """
            macOS is keeping the runner out of “\(folder)”. Answer its question on that Mac’s screen, \
            or allow Transom there in \(setting).
            """)
        }
        return error.message
    }

    static func text(for refusal: ConnectionRefusal) -> String {
        switch refusal {
        case .wrongKey: String(localized: "Its key has changed. If you expected that, remove it and pair again.")
        case .notPaired: String(localized: "This Mac isn’t paired with it any more. Remove it and pair again.")
        case .updateApp: String(localized: "Update Transom on this Mac to use it.")
        case .updateRunner: String(localized: "Update Transom on that computer to use it.")
        }
    }
}

extension JSONValue {
    subscript(key: String) -> String? {
        if case let .object(members) = self, case let .string(text) = members[key] {
            return text
        }
        return nil
    }

    func number(_ key: String) -> Int? {
        if case let .object(members) = self, case let .integer(number) = members[key] {
            return Int(number)
        }
        return nil
    }
}
#endif
