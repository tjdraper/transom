#if os(macOS)
import CryptoKit
import Foundation
import Security
import TransomKit

enum KeychainFailure: Error {
    case secureEnclaveUnavailable
    /// Only a copy signed with a team's certificate has a keychain group of its own.
    case unsignedCopy
    case refused(OSStatus)
}

/// A runner this Mac is paired with, and this Mac's key for it.
///
/// The key is made in the Secure Enclave, and `keyData` is only its wrapped form, which works for any
/// program on this Mac. So it's kept in the keychain under the app's own access group, where no other
/// program can read it. The runner's pinned key is kept with it, since a program that could change that
/// could put a runner of its own in place of this one.
struct PairedRunnerCredential: Codable {
    let runner: PairedRunner
    let keyData: Data
}

enum PairedRunnerKeychain {
    private static let service = "transom.paired-runner"

    /// A new key for one runner, so no two runners can tell they share a device.
    static func makeKey() throws -> SecureEnclave.P256.Signing.PrivateKey {
        guard SecureEnclave.isAvailable else {
            throw KeychainFailure.secureEnclaveUnavailable
        }
        // It never asks for Touch ID, since every connection signs in, in the background too.
        let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil
        )
        guard let access else {
            throw KeychainFailure.secureEnclaveUnavailable
        }
        return try SecureEnclave.P256.Signing.PrivateKey(accessControl: access)
    }

    static func save(_ credential: PairedRunnerCredential) throws {
        try delete(credential.runner)
        var item = query(account: credential.runner.keyHash)
        item[kSecValueData as String] = try JSONEncoder().encode(credential)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        try check(SecItemAdd(item as CFDictionary, nil))
    }

    static func all() throws -> [PairedRunnerCredential] {
        var query = query(account: nil)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return []
        }
        try check(status)
        return try (result as? [Data] ?? []).map { try JSONDecoder().decode(PairedRunnerCredential.self, from: $0) }
    }

    static func delete(_ runner: PairedRunner) throws {
        let status = SecItemDelete(query(account: runner.keyHash) as CFDictionary)
        if status != errSecItemNotFound {
            try check(status)
        }
    }

    private static func check(_ status: OSStatus) throws {
        if status == errSecMissingEntitlement {
            throw KeychainFailure.unsignedCopy
        }
        guard status == errSecSuccess else {
            throw KeychainFailure.refused(status)
        }
    }

    private static func query(account: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false,
            kSecAttrService as String: service,
        ]
        query[kSecAttrAccount as String] = account
        return query
    }
}

extension SecureEnclave.P256.Signing.PrivateKey {
    nonisolated var signer: @Sendable (Data) throws -> String {
        { try signature(for: $0).derRepresentation.base64EncodedString() }
    }
}
#endif
