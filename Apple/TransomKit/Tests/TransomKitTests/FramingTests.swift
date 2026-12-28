import Foundation
import Testing
import TransomKit

private struct FramingFixture: Decodable {
    struct Case: Decodable {
        let name: String
        let pieces: [Data]
        let messages: [String]
        let refused: Bool?
    }

    let limit: Int
    let cases: [Case]
}

struct FramingTests {
    @Test func passesTheSharedTable() throws {
        let fixture = try SharedFixtures.table("framing.json", as: FramingFixture.self)

        #expect(!fixture.cases.isEmpty)
        for test in fixture.cases {
            // Arrange
            let reader = FrameReader(limit: fixture.limit)
            var messages: [[UInt8]] = []
            var refused = false

            // Act
            do {
                for piece in test.pieces {
                    reader.append(piece)
                    while let body = try reader.next() {
                        _ = try Envelope(body: body)
                        messages.append(Array(body))
                    }
                }
            } catch is FramingError {
                refused = true
            } catch is MalformedMessage {
                refused = true
            }

            // Assert
            #expect(messages == test.messages.map { Array($0.utf8) }, "\(test.name)")
            #expect(refused == (test.refused ?? false), "\(test.name)")
        }
    }

    @Test func raisingTheLimitAppliesToWhatHasNotBeenTaken() throws {
        let body = Data(repeating: 0x20, count: FrameLimit.unauthenticated + 1)
        let framed = try FrameWriter.frame(body)
        let reader = FrameReader(limit: FrameLimit.unauthenticated)

        reader.limit = FrameLimit.signedIn
        reader.append(framed + framed.prefix(2))

        #expect(try reader.next() == body)
        #expect(try reader.next() == nil)
    }

    @Test func staysRefused() throws {
        let reader = FrameReader(limit: 1)
        reader.append(Data([0, 0, 0, 2]))

        #expect(throws: FramingError.messageTooLarge(size: 2, limit: 1)) { try reader.next() }
        reader.append(Data([0, 0, 0, 1, 0x20]))
        #expect(throws: FramingError.messageTooLarge(size: 2, limit: 1)) { try reader.next() }
    }

    @Test func refusesToWriteWhatTheOtherSideWouldRefuse() {
        #expect(throws: FramingError.emptyMessage) { try FrameWriter.frame(Data()) }
        #expect(throws: FramingError.messageTooLarge(size: 2, limit: 1)) {
            try FrameWriter.frame(Data([1, 2]), limit: 1)
        }
    }
}
