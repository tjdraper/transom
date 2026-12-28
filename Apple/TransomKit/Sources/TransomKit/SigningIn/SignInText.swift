import CryptoKit
import Foundation

/// What a device signs to sign in, and the hash of the key it pins.
public enum SignInText {
    public static func data(keyHash: String, deviceID: String, nonce: String) -> Data {
        Data(["transom-sign-in-v1", keyHash, deviceID, nonce].joined(separator: "\n").utf8)
    }

    /// The SHA-256 of a public key's uncompressed X9.63 form.
    public static func keyHash(publicKey: Data) -> String {
        Data(SHA256.hash(data: publicKey)).base64EncodedString()
    }
}
