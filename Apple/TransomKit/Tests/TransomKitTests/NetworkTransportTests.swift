#if os(macOS)
import Foundation
import Network
import Security
import Synchronization
import Testing
@testable import TransomKit

private final class Received: Sendable {
    let data = Mutex(Data())
}

/// Answers over TLS on a loopback port the system chooses, with a key made for the test.
private final class TLSServer: Sendable {
    let keyHash: String
    private let received = Received()
    private let listener: NWListener

    var address: String {
        "127.0.0.1:\(listener.port?.rawValue ?? 0)"
    }

    var hasReceivedNothing: Bool {
        received.data.withLock(\.isEmpty)
    }

    init(oldestTLS: tls_protocol_version_t = .TLSv13, newestTLS: tls_protocol_version_t = .TLSv13) async throws {
        let identity = try Self.makeIdentity()
        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)
        let key = try #require(certificate.flatMap(SecCertificateCopyKey))
        keyHash = SignInText.keyHash(publicKey: try #require(SecKeyCopyExternalRepresentation(key, nil) as Data?))

        let tls = NWProtocolTLS.Options()
        let localIdentity = try #require(sec_identity_create(identity))
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, localIdentity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, oldestTLS)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, newestTLS)
        let parameters = NWParameters(tls: tls)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [received] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, _, _ in
                received.data.withLock { $0 += data ?? Data() }
                connection.send(content: data, completion: .idempotent)
            }
        }
        let started = Mutex<CheckedContinuation<Void, Never>?>(nil)
        await withCheckedContinuation { continuation in
            started.withLock { $0 = continuation }
            listener.stateUpdateHandler = { state in
                if case .ready = state {
                    started.withLock { $0.take() }?.resume()
                }
            }
            listener.start(queue: .global())
        }
    }

    deinit {
        listener.cancel()
    }

    /// Importing two at once sometimes succeeds with no identity in what it gives back.
    private static let importing = NSLock()

    // In memory only, and never in the keychain.
    private static func makeIdentity() throws -> SecIdentity {
        let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try openssl("ecparam -name prime256v1 -genkey -noout -out key.pem", in: folder)
        try openssl("req -new -x509 -key key.pem -out certificate.pem -days 2 -subj /CN=test", in: folder)
        try openssl("pkcs12 -export -inkey key.pem -in certificate.pem -out both.p12 -passout pass:test", in: folder)
        let options = [kSecImportExportPassphrase: "test", kSecImportToMemoryOnly: true] as CFDictionary
        var items: CFArray?
        let both = try Data(contentsOf: folder.appending(path: "both.p12"))
        let status = importing.withLock { SecPKCS12Import(both as CFData, options, &items) }
        try #require(status == errSecSuccess)
        let item = try #require((items as? [[String: Any]])?.first?[kSecImportItemIdentity as String])
        return item as! SecIdentity // swiftlint:disable:this force_cast
    }

    private static func openssl(_ arguments: String, in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/openssl")
        process.arguments = arguments.split(separator: " ").map(String.init)
        process.currentDirectoryURL = folder
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }
}

struct NetworkTransportTests {
    @Test func aRunnerWithThePinnedKeyAnswers() async throws {
        // Arrange
        let server = try await TLSServer()

        // Act. The first address has nothing listening.
        let transport = try await NetworkTransport.network(
            addresses: ["127.0.0.1:1", server.address], keyHash: server.keyHash
        )
        try transport.send(Data("{}".utf8))

        // Assert
        for try await messages in transport.messages {
            #expect(messages == [Data("{}".utf8)])
            break
        }
        transport.close()
    }

    @Test func aRunnerWithAnotherKeyIsRefusedBeforeAnythingIsSent() async throws {
        // Arrange
        let server = try await TLSServer()
        let other = Data(repeating: 7, count: 32).base64EncodedString()

        // Act and assert
        await #expect(throws: ConnectionFailure.wrongKey) {
            _ = try await NetworkTransport.network(addresses: [server.address], keyHash: other)
        }
        #expect(server.hasReceivedNothing)
    }

    @Test func anOlderTLSIsRefused() async throws {
        // Arrange
        let server = try await TLSServer(oldestTLS: .TLSv12, newestTLS: .TLSv12)

        // Act and assert
        await #expect(throws: ConnectionFailure.unreachable) {
            _ = try await NetworkTransport.network(addresses: [server.address], keyHash: server.keyHash)
        }
    }

    @Test(arguments: ["", "host", "host:", ":80", "host:0", "host:70000", "[::1]", "[::1]80"])
    func aBadAddressIsRefused(_ address: String) {
        #expect(RunnerAddress.endpoint(address) == nil)
    }

    @Test func addressesAreRead() {
        #expect(RunnerAddress.endpoint("100.64.0.2:4600") == .hostPort(host: "100.64.0.2", port: 4600))
        #expect(RunnerAddress.endpoint("[2001:db8::2]:4600") == .hostPort(host: "2001:db8::2", port: 4600))
    }
}
#endif
