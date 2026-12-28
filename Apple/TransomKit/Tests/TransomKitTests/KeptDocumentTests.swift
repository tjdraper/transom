import Foundation
import Testing
@testable import TransomKit

struct KeptDocumentTests {
    private static let state = """
    {"path":"/a","file":"present","writable":true,"encoding":"utf-8","unsaved":false,"conflicts":[]}
    """

    private static func file(_ edits: String) -> Data {
        let shared = #"{"documentId":"doc_1","version":1,"text":"ab","state":\#(state)}"#
        return Data(#"[{"path":"/a","shared":\#(shared),\#(edits)}]"#.utf8)
    }

    @Test(arguments: [
        #""typed":[{"start":5,"end":6,"text":""}]"#,
        #""waiting":{"editId":"e","changes":[{"start":0,"end":9,"text":""}]},"typed":[]"#,
        #""waiting":{"editId":"e","changes":[{"start":0,"end":2,"text":""}]},"typed":[{"start":1,"end":1,"text":"x"}]"#,
        #""typed":[{"start":0"#,
    ])
    func refusesDamagedEdits(_ edits: String) {
        #expect(throws: (any Error).self) { try KeptDocument.documents(from: Self.file(edits)) }
    }

    @Test func readsBackWhatItWrote() throws {
        // Arrange
        let edits = #""waiting":{"editId":"e","changes":[{"start":0,"end":1,"text":"é"}]},"typed":[]"#
        let kept = try KeptDocument.documents(from: Self.file(edits))

        // Act
        let read = try KeptDocument.documents(from: KeptDocument.data(for: kept))

        // Assert
        #expect(read == kept)
        #expect(Array(OpenDocument(kept: try #require(read.first)) { "" }.text.utf8) == Array("éb".utf8))
    }

    @Test func uploadsInPieces() throws {
        // Arrange. The last letter of the first piece would be cut in half.
        let text = String(repeating: "a", count: (1 << 20) - 1) + "é" + String(repeating: "b", count: 10)
        let shared = SharedText(documentID: "doc_1", version: 1, text: text)
        let kept = KeptDocument(path: "/a", shared: shared, waiting: nil, typed: [])
        let document = OpenDocument(kept: kept) { "" }
        document.step = .upload
        document.upload = OpenDocument.Upload(documentID: "doc_2")

        // Act
        let firstDue = try #require(try document.next(canClose: true))
        let first = try firstDue.params.decode(as: DocumentUpload.self)
        try document.answered(firstDue.request, with: Envelope(result: .object(["uploadId": .string("u_1")])))
        let last = try #require(try document.next(canClose: true)).params.decode(as: DocumentUpload.self)

        // Assert
        #expect(first.text.utf8.count == (1 << 20) - 1)
        #expect(first.done == nil)
        #expect(Array((first.text + last.text).utf8) == Array(text.utf8))
        #expect(last.done == true)
        #expect(last.uploadID == "u_1")
    }
}
