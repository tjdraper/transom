/// A text that can also be null, or left out, which mean different things.
public enum SentText: Equatable, Sendable {
    case leftOut
    case null
    case text(String)

    public var text: String? {
        if case let .text(text) = self {
            return text
        }
        return nil
    }
}

extension KeyedDecodingContainer {
    func decodeSentText(forKey key: Key) throws -> SentText {
        guard contains(key) else {
            return .leftOut
        }
        return try decodeNil(forKey: key) ? .null : .text(decode(String.self, forKey: key))
    }
}

extension KeyedEncodingContainer {
    mutating func encodeSentText(_ value: SentText, forKey key: Key) throws {
        switch value {
        case .leftOut: break
        case .null: try encodeNil(forKey: key)
        case let .text(text): try encode(text, forKey: key)
        }
    }
}
