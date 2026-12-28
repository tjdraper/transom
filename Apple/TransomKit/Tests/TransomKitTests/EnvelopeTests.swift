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
