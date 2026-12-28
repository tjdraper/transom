import Foundation

/// The text isn't a whole pairing code.
public struct BadPairingCode: Error, Equatable, Sendable {}

/// What a new device needs to find a runner, check its key, and pair.
public struct PairingCode: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case name, addresses, keyHash, token, expiresAt
    }

    private static let prefix = "transom-pair-1."
    private static let keyHashSize = 32

    public let name: String
    public let addresses: [String]
    public let keyHash: String
    public let token: String
    public let expiresAt: Date

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        addresses = try container.decode([String].self, forKey: .addresses)
        keyHash = try container.decode(String.self, forKey: .keyHash)
        token = try container.decode(String.self, forKey: .token)
        let expiry = try container.decode(String.self, forKey: .expiresAt)
        expiresAt = try (try? Date(expiry, strategy: .iso8601))
            ?? Date(expiry, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    /// Reads a code, with any space around it left out.
    public init(text: String) throws {
        let trimmed = Self.trimmingSpace(text)
        guard trimmed.utf8.starts(with: Self.prefix.utf8),
              let body = Self.decodeBase64URL(trimmed.utf8.dropFirst(Self.prefix.utf8.count)),
              let code = try? StrictJSONParser.parse(body).decode(as: PairingCode.self),
              Data(base64Encoded: code.keyHash)?.count == Self.keyHashSize,
              !code.token.isEmpty, !code.addresses.isEmpty, code.expiresAt != Self.zeroTime else {
            throw BadPairingCode()
        }
        self = code
    }

    private static func trimmingSpace(_ text: String) -> String {
        let fromStart = text.unicodeScalars.drop(while: \.properties.isWhitespace)
        let fromEnd = fromStart.reversed().drop(while: \.properties.isWhitespace)
        return String(String.UnicodeScalarView(fromEnd.reversed()))
    }

    // What the runner's language writes for a time that was never set.
    private static let zeroTime = try? Date("0001-01-01T00:00:00Z", strategy: .iso8601)

    // Without padding, as §5 of the spec says. Line breaks are skipped, as the runner's decoder does.
    private static func decodeBase64URL(_ encoded: some Sequence<UInt8>) -> Data? {
        var standard: [UInt8] = []
        for byte in encoded where byte != UInt8(ascii: "\n") && byte != UInt8(ascii: "\r") {
            switch byte {
            case UInt8(ascii: "-"): standard.append(UInt8(ascii: "+"))
            case UInt8(ascii: "_"): standard.append(UInt8(ascii: "/"))
            case UInt8(ascii: "+"), UInt8(ascii: "/"), UInt8(ascii: "="): return nil
            default: standard.append(byte)
            }
        }
        while !standard.count.isMultiple(of: 4) {
            standard.append(UInt8(ascii: "="))
        }
        return Data(base64Encoded: Data(standard))
    }
}
