import Foundation
import Testing
@testable import TransomKit

/// A session with one file refused and another, `doc_1`, open.
private struct RefusedFile {
    let session: RunnerSession
    let refused: OpenDocument
    let good: OpenDocument
}

struct SessionTests {
    private static let client = ClientInfo(kind: "app", version: "1.0", platform: "macOS")

    private static func sessionWithARefusedFile() throws -> RefusedFile {
        let session = RunnerSession(options: SessionOptions(client: client, interactive: true) { "e_1" })
        session.connected()
        let answer = { (body: String) in
            let sent = try #require(try session.next(), "nothing was sent")
            var envelope = try Envelope(body: Data(body.utf8))
            envelope.id = sent.id
            try session.receive(envelope)
        }
        try answer(#"{"result":{"protocol":{"version":1,"oldest":1},"features":[],"signedIn":true}}"#)
        let refused = session.open("/refused")
        let good = session.open("/good")
        try answer(#"{"error":{"code":1020,"message":"no"}}"#)
        try answer("""
        {"result":{"documentId":"doc_1","version":1,"size":1,"lines":1,"text":"a",\
        "state":{"path":"/good","file":"present","writable":true,"encoding":"utf-8","unsaved":false,"conflicts":[]}}}
        """)
        return RefusedFile(session: session, refused: refused, good: good)
    }

    private static func savedIDs(by session: RunnerSession) throws -> [String] {
        let message = try #require(try session.next(), "nothing was sent")
        try #require(message.method == "documents/save")
        return try #require(message.params).decode(as: DocumentSave.self).documents.map(\.documentID)
    }

    @Test func aDocumentThatCantBeOpenedBlocksNoSave() throws {
        // Arrange
        let opened = try Self.sessionWithARefusedFile()

        // Act
        opened.session.save([opened.refused, opened.good])

        // Assert
        #expect(try Self.savedIDs(by: opened.session) == ["doc_1"])
        #expect(opened.session.documents.count == 2)
    }

    @Test func aDocumentThatCantBeOpenedCloses() throws {
        // Arrange
        let opened = try Self.sessionWithARefusedFile()

        // Act
        opened.session.save([opened.refused, opened.good])
        opened.refused.close()

        // Assert
        #expect(try Self.savedIDs(by: opened.session) == ["doc_1"])
        #expect(opened.session.documents.count == 1)
    }

    @Test func aDocumentThatCantBeOpenedIsTriedAgain() throws {
        // Arrange
        let opened = try Self.sessionWithARefusedFile()

        // Act
        let again = opened.session.open("/refused")

        // Assert
        #expect(again === opened.refused)
        #expect(again.refusal == nil)
        #expect(try opened.session.next()?.method == "document/open")
    }

    @Test func aClosedDocumentStaysClosedWhenTheConnectionDrops() throws {
        // Arrange
        let opened = try Self.sessionWithARefusedFile()
        opened.refused.close()
        opened.good.close()
        try #require(try opened.session.next()?.method == "document/close")

        // Act
        opened.session.disconnected()

        // Assert
        #expect(opened.session.documents.isEmpty)
    }

    @Test func aFileIsntClosedWhileAnotherIsOpening() throws {
        // Arrange
        let opened = try Self.sessionWithARefusedFile()
        _ = opened.session.open("/link")
        try #require(try opened.session.next()?.method == "document/open")

        // Act
        opened.good.close()

        // Assert
        #expect(try opened.session.next() == nil)
    }
}
