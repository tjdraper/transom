import CryptoKit
import Foundation
import Testing
import TransomKit

private struct SigningFixture: Decodable {
    struct Case: Decodable {
        let name: String
        let keyHash: String
        let deviceId: String
        let nonce: String
        let signature: Data
        let accepted: Bool
    }

    let publicKey: Data
    let publicKeyHash: String
    let signed: String
    let cases: [Case]
}

private struct PairingCodeFixture: Decodable {
    struct Case: Decodable {
        let name: String
        let code: String
        let holds: PairingCode?
        let refused: Bool?
    }

    let cases: [Case]
}

struct SigningTests {
    @Test func passesTheSharedSigningTable() throws {
        let fixture = try SharedFixtures.table("signing.json", as: SigningFixture.self)
        let key = try P256.Signing.PublicKey(x963Representation: fixture.publicKey)

        #expect(SignInText.keyHash(publicKey: fixture.publicKey) == fixture.publicKeyHash)
        #expect(!fixture.cases.isEmpty)
        for test in fixture.cases {
            let text = SignInText.data(keyHash: test.keyHash, deviceID: test.deviceId, nonce: test.nonce)
            if test.accepted {
                #expect(text == Data(fixture.signed.utf8), "\(test.name)")
            }
            let signature = try? P256.Signing.ECDSASignature(derRepresentation: test.signature)
            let isAccepted = signature.map { key.isValidSignature($0, for: text) } ?? false
            #expect(isAccepted == test.accepted, "\(test.name)")
        }
    }

    @Test func passesTheSharedPairingCodeTable() throws {
        let fixture = try SharedFixtures.table("pairing-code.json", as: PairingCodeFixture.self)

        #expect(!fixture.cases.isEmpty)
        for test in fixture.cases {
            if test.refused == true {
                #expect(throws: BadPairingCode.self, "\(test.name)") { try PairingCode(text: test.code) }
                continue
            }
            #expect(try PairingCode(text: test.code) == test.holds, "\(test.name)")
        }
    }
}
