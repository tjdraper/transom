import Foundation
import Testing
import TransomKit

struct EnvelopeTests {
    @Test(arguments: [
        #"{"a":1,}"#,
        #"{"a":[1,]}"#,
        #"{"a":1}{}"#,
        #"{"a":01}"#,
        #"{"a":1.}"#,
        #"{"a":"\q"}"#,
        "{\"a\":\"\u{1}\"}",
        "\u{FEFF}{}",
        #"{"a":"\ud83d"}"#,
        #"{"id":1.5}"#,
        #"{"id":"1"}"#,
        "{\"a\":" + String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000) + "}",
    ])
    func refusesWhatIsNotOneStrictObject(_ body: String) {
        #expect(throws: MalformedMessage.self) { try Envelope(body: Data(body.utf8)) }
    }

    @Test func keepsStringsByteForByte() throws {
        // Arrange
        let text = "\u{FEFF}e\u{301} é \u{0}\r\n\u{2028}😀/\"\\"
        let sent = Envelope(id: 1, result: .object(["text": .string(text)]))

        // Act
        let received = try Envelope(body: sent.encoded())

        // Assert
        let result = try #require(received.result).decode(as: [String: String].self)
        #expect(Array(try #require(result["text"]).utf8) == Array(text.utf8))
    }

    @Test func tellsNullFromLeftOut() throws {
        let envelope = try Envelope(body: Data(#"{"id":null,"params":null}"#.utf8))

        #expect(envelope.id == nil)
        #expect(envelope.params == .null)
        #expect(envelope.result == nil)
    }
}

struct FileTimeTests {
    @Test(arguments: [
        ("\"2026-03-01T09:30:00Z\"", 1_772_357_400, 0),
        ("\"2026-03-01T09:30:00.000000007Z\"", 1_772_357_400, 7),
        ("\"2026-03-01T09:30:00.120000000Z\"", 1_772_357_400, 120_000_000),
        ("\"1969-12-31T23:59:59.500000000Z\"", -1, 500_000_000),
    ])
    func aTimeKeepsEveryNanosecond(text: String, seconds: Int, nanoseconds: Int) throws {
        let time = try JSONDecoder().decode(FileTime.self, from: Data(text.utf8))
        #expect(time == FileTime(seconds: seconds, nanoseconds: nanoseconds))
        #expect(try String(data: JSONEncoder().encode(time), encoding: .utf8) == text)
    }

    @Test(arguments: ["\"2026-03-01T09:30:00+01:00\"", "\"soon\"", "\"\"", "\"2026-03-01T09:30:00.x1Z\""])
    func whatIsntATimeIsRefused(text: String) {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(FileTime.self, from: Data(text.utf8)) }
    }

    @Test func aTimeWithFewerDigitsIsRead() throws {
        let time = try JSONDecoder().decode(FileTime.self, from: Data("\"2026-03-01T09:30:00.25Z\"".utf8))
        #expect(time.nanoseconds == 250_000_000)
    }
}
