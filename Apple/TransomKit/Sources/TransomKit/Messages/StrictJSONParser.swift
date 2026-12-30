import Foundation

/// A body that isn't one JSON object of valid Unicode. The connection it came on is closed without
/// an answer.
public struct MalformedMessage: Error, Equatable, Sendable {}

/// Reads exactly the JSON of RFC 8259. Foundation's decoder accepts trailing commas, unknown escapes,
/// raw control characters, and more, all of which §2 of the spec refuses.
struct StrictJSONParser {
    // Keeps a hostile message from overflowing the stack, here or in whatever walks the value later.
    private static let depthLimit = 256

    private let bytes: [UInt8]
    private var position = 0
    private var depth = 0

    static func parse(_ data: Data) throws -> JSONValue {
        // Only strings can have more than ASCII, and each is checked as it's read.
        var parser = StrictJSONParser(bytes: Array(data))
        let value = try parser.value()
        parser.skipSpace()
        guard parser.position == parser.bytes.count else {
            throw MalformedMessage()
        }
        return value
    }

    private static func text(_ bytes: some Collection<UInt8>) throws -> String {
        guard let text = String(validating: bytes, as: UTF8.self) else {
            throw MalformedMessage()
        }
        return text
    }

    private var peeked: UInt8? {
        position < bytes.count ? bytes[position] : nil
    }

    private mutating func take() throws -> UInt8 {
        guard let byte = peeked else {
            throw MalformedMessage()
        }
        position += 1
        return byte
    }

    private mutating func skip(_ character: Unicode.Scalar) -> Bool {
        guard peeked == UInt8(ascii: character) else {
            return false
        }
        position += 1
        return true
    }

    private mutating func expect(_ text: String) throws {
        for byte in text.utf8 where try take() != byte {
            throw MalformedMessage()
        }
    }

    private mutating func skipSpace() {
        while let byte = peeked, byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D {
            position += 1
        }
    }

    private mutating func value() throws -> JSONValue {
        skipSpace()
        switch peeked {
        case UInt8(ascii: "{"):
            return try nested { try $0.object() }
        case UInt8(ascii: "["):
            return try nested { try $0.array() }
        case UInt8(ascii: "\""):
            return .string(try string())
        case UInt8(ascii: "t"):
            try expect("true")
            return .bool(true)
        case UInt8(ascii: "f"):
            try expect("false")
            return .bool(false)
        case UInt8(ascii: "n"):
            try expect("null")
            return .null
        default:
            return try number()
        }
    }

    private mutating func nested(_ read: (inout Self) throws -> JSONValue) throws -> JSONValue {
        depth += 1
        guard depth <= Self.depthLimit else {
            throw MalformedMessage()
        }
        position += 1
        let value = try read(&self)
        depth -= 1
        return value
    }

    private mutating func object() throws -> JSONValue {
        var members: [String: JSONValue] = [:]
        skipSpace()
        if skip("}") {
            return .object(members)
        }
        repeat {
            skipSpace()
            guard peeked == UInt8(ascii: "\"") else {
                throw MalformedMessage()
            }
            let name = try string()
            skipSpace()
            try expect(":")
            members[name] = try value()
            skipSpace()
        } while skip(",")
        try expect("}")
        return .object(members)
    }

    private mutating func array() throws -> JSONValue {
        var elements: [JSONValue] = []
        skipSpace()
        if skip("]") {
            return .array(elements)
        }
        repeat {
            elements.append(try value())
            skipSpace()
        } while skip(",")
        try expect("]")
        return .array(elements)
    }

    private mutating func string() throws -> String {
        position += 1
        var text: [UInt8] = []
        while true {
            // Most of a string is copied as it is, many bytes at once, since a large file comes as long ones.
            let end = endOfPlainText()
            text.append(contentsOf: bytes[position ..< end])
            position = end
            switch try take() {
            case UInt8(ascii: "\""): return try Self.text(text)
            case UInt8(ascii: "\\"): try takeEscaped(into: &text)
            default: throw MalformedMessage()
            }
        }
    }

    /// Where the next byte is that ends a string, starts an escape, or can't be in one.
    private func endOfPlainText() -> Int {
        bytes.withUnsafeBufferPointer { bytes in
            var end = position
            while end < bytes.count, bytes[end] >= 0x20, bytes[end] != UInt8(ascii: "\""),
                  bytes[end] != UInt8(ascii: "\\") {
                end += 1
            }
            return end
        }
    }

    private mutating func takeEscaped(into text: inout [UInt8]) throws {
        switch try take() {
        case UInt8(ascii: "\""): text.append(UInt8(ascii: "\""))
        case UInt8(ascii: "\\"): text.append(UInt8(ascii: "\\"))
        case UInt8(ascii: "/"): text.append(UInt8(ascii: "/"))
        case UInt8(ascii: "b"): text.append(0x08)
        case UInt8(ascii: "f"): text.append(0x0C)
        case UInt8(ascii: "n"): text.append(0x0A)
        case UInt8(ascii: "r"): text.append(0x0D)
        case UInt8(ascii: "t"): text.append(0x09)
        case UInt8(ascii: "u"): text.append(contentsOf: String(try escapedScalar()).utf8)
        default: throw MalformedMessage()
        }
    }

    // A surrogate with no partner isn't Unicode, and replacing it would change a file's text.
    private mutating func escapedScalar() throws -> Character {
        var code = try hexUnit()
        if (0xD800 ... 0xDBFF).contains(code) {
            try expect("\\u")
            let low = try hexUnit()
            guard (0xDC00 ... 0xDFFF).contains(low) else {
                throw MalformedMessage()
            }
            code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
        }
        guard let scalar = Unicode.Scalar(code) else {
            throw MalformedMessage()
        }
        return Character(scalar)
    }

    private mutating func hexUnit() throws -> UInt32 {
        var unit: UInt32 = 0
        for _ in 0 ..< 4 {
            guard let digit = Character(Unicode.Scalar(try take())).hexDigitValue else {
                throw MalformedMessage()
            }
            unit = unit << 4 | UInt32(digit)
        }
        return unit
    }

    private mutating func digits() throws {
        var found = false
        while let byte = peeked, (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte) {
            position += 1
            found = true
        }
        guard found else {
            throw MalformedMessage()
        }
    }

    private mutating func number() throws -> JSONValue {
        let start = position
        _ = skip("-")
        if !skip("0") {
            try digits()
        }
        var isWhole = true
        if skip(".") {
            isWhole = false
            try digits()
        }
        if skip("e") || skip("E") {
            isWhole = false
            _ = skip("+") || skip("-")
            try digits()
        }
        let text = try Self.text(bytes[start ..< position])
        if isWhole, let whole = Int64(text) {
            return .integer(whole)
        }
        guard let value = Double(text), value.isFinite else {
            throw MalformedMessage()
        }
        return .number(value)
    }
}
