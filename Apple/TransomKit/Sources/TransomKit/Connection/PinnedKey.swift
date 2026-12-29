import CryptoKit
import Foundation
import Network
import Security

/// Checks a runner's certificate against the key its device pinned when it paired. The certificate
/// is self-signed, so only its key counts, and not its chain, name, or dates (§4 of the spec).
enum PinnedKey {
    /// TLS 1.3 that ends the handshake, before anything is sent, unless the runner's key hashes to
    /// `keyHash`.
    static func tlsOptions(keyHash: String, onWrongKey: @escaping @Sendable () -> Void) -> NWProtocolTLS.Options {
        let options = NWProtocolTLS.Options()
        let security = options.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(security, .TLSv13)
        sec_protocol_options_set_max_tls_protocol_version(security, .TLSv13)
        // A resumed session would skip the check below.
        sec_protocol_options_set_tls_resumption_enabled(security, false)
        sec_protocol_options_set_tls_tickets_enabled(security, false)
        sec_protocol_options_set_verify_block(security, { _, trust, complete in
            let trust = sec_trust_copy_ref(trust).takeRetainedValue()
            let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate]
            let isRight = chain?.first.flatMap(hash(of:)) == keyHash
            if !isRight {
                onWrongKey()
            }
            complete(isRight)
        }, DispatchQueue(label: "transom.pinned-key"))
        return options
    }

    private static func hash(of certificate: SecCertificate) -> String? {
        guard let key = SecCertificateCopyKey(certificate),
              let raw = SecKeyCopyExternalRepresentation(key, nil) as Data? else {
            return nil
        }
        return SignInText.keyHash(publicKey: raw)
    }
}
