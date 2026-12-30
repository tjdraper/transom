import Foundation
import Testing
@testable import TransomKit

/// Edits to a large text, whose own text is only on the runner until there's no connection.
struct KeptEditsTests {
    private static let state = DocumentState(path: "/a", file: "present", writable: true, encoding: "utf-8")

    private let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    private func editedDocument() throws -> OpenDocument {
        let shared = SharedText(documentID: "doc_1", version: 3, text: "a large é text\n", state: Self.state)
        let kept = KeptDocument(path: "/a", shared: shared, waiting: nil, typed: [])
        let document = OpenDocument(kept: kept) { "e_1" }
        try document.type([Change(start: 0, end: 0, text: "typed ")])
        return document
    }

    private func edits() -> KeptEdits {
        KeptEdits(folder: folder, smallText: 4)
    }

    private func files(ending suffix: String) throws -> Int {
        try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .count { $0.hasSuffix(suffix) }
    }

    @Test func whileConnectedOnlyWhatWasTypedIsWritten() throws {
        // Arrange
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try editedDocument()

        // Act
        let due = try edits().keep([document], isConnected: true)
        let read = try #require(edits().read().first)

        // Assert
        #expect(due.isEmpty)
        #expect(try files(ending: ".text") == 0)
        #expect(read.missingText == document.shared.text.end)
        #expect(read.typed == document.typed)
        #expect(read.shared.version == 3)
    }

    @Test func withoutAConnectionTheTextIsWrittenOnce() throws {
        // Arrange
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try editedDocument()
        let edits = edits()

        // Act
        let due = try edits.keep([document], isConnected: false)
        let meanwhile = try edits.keep([document], isConnected: false)
        let text = try #require(due.first)
        try text.write()
        try edits.finish(text, isWritten: true, for: [document])
        try document.type([Change(start: 0, end: 0, text: "more ")])
        let later = try edits.keep([document], isConnected: false)
        let read = try #require(self.edits().read().first)

        // Assert
        #expect(due.count == 1 && meanwhile.isEmpty && later.isEmpty)
        #expect(try files(ending: ".text") == 1)
        #expect(read.missingText == nil)
        #expect(try read.text() == "more typed a large é text\n")
    }

    @Test func aTextThatChangedWhileItWasWrittenIsntUsed() throws {
        // Arrange
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try editedDocument()
        let edits = edits()
        let text = try #require(try edits.keep([document], isConnected: false).first)
        try text.write()

        // Act
        document.shared.text = "another"
        try edits.finish(text, isWritten: true, for: [document])

        // Assert
        #expect(try files(ending: ".text") == 0)
        #expect(try edits.keep([document], isConnected: false).count == 1)
    }

    /// Answers the messages that open the file, and gives what was asked.
    private func open(_ kept: KeptDocument, answer: String) throws -> (RunnerSession, asked: DocumentOpenRequest) {
        let client = ClientInfo(kind: "app", version: "1.0", platform: "macOS")
        let session = RunnerSession(options: SessionOptions(client: client, interactive: true) { "e_1" }, kept: [kept])
        session.connected()
        var asked: DocumentOpenRequest?
        for body in [#"{"protocol":{"version":1,"oldest":1},"features":[],"signedIn":true}"#, answer] {
            let sent = try #require(try session.next())
            asked = try? sent.params?.decode(as: DocumentOpenRequest.self)
            var envelope = try Envelope(body: Data(#"{"result":\#(body)}"#.utf8))
            envelope.id = sent.id
            try session.receive(envelope)
        }
        return (session, try #require(asked))
    }

    private func answer(_ rest: String) -> String {
        """
        {"documentId":"doc_1","version":4,"size":5,"lines":1,\(rest),"state":{"path":"/a","file":"present",\
        "writable":true,"encoding":"utf-8","unsaved":true,"conflicts":[]}}
        """
    }

    @Test func editsToATextOnlyTheRunnerHasAreSent() throws {
        // Arrange
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try edits().keep([editedDocument()], isConnected: true)
        let kept = try #require(edits().read().first)

        // Act
        let (session, asked) = try open(kept, answer: answer(#""from":3,"changes":null"#))
        let edit = try #require(try session.next()?.params).decode(as: DocumentEdit.self)

        // Assert
        #expect(asked.have == HeldText(documentID: "doc_1", version: 3, hash: nil, size: 16))
        #expect(edit.version == 3 && edit.changes == [Change(start: 0, end: 0, text: "typed ")])
    }

    @Test func editsToATextThatNobodyHasStayOnDisk() throws {
        // Arrange
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try edits().keep([editedDocument()], isConnected: true)
        let edits = edits()
        let kept = try #require(edits.read().first)

        // Act
        let (session, _) = try open(kept, answer: answer(#""text":"other""#))
        try edits.adopt(session.documents)
        _ = try edits.keep(session.documents, isConnected: true)
        let opened = session.open("/a")

        // Assert
        #expect(edits.hasUnreadable)
        #expect(try files(ending: ".edits") == 1)
        #expect(!opened.isLost && !opened.isLoaded, "the file itself can still be opened")
        #expect(try session.next()?.method == "document/open")
    }
}
