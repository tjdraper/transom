import CxxStdlib
import Foundation
import Testing
@testable import Transom
import TransomCore

struct EditorPositionTests {
    private static func document(_ text: String) -> transom.Document {
        let document: transom.Document = transom.Document.create()
        document.setText(std.string(text))
        return document
    }

    @Test func aPositionComesBack() {
        // Arrange
        let document = Self.document(String(repeating: "日本 line\n", count: 200))
        let before: transom.DocumentView = transom.DocumentView.create(document)
        before.restore(EditorPosition(
            anchor: .init(line: 120, column: 1), head: .init(line: 121, column: 4), topLine: 100, rowInTopLine: 0.5
        ), in: document)
        let position = before.editorPosition(in: document)

        // Act
        let after: transom.DocumentView = transom.DocumentView.create(document)
        after.restore(position, in: document)

        // Assert
        #expect(position == EditorPosition(
            anchor: .init(line: 120, column: 1), head: .init(line: 121, column: 4), topLine: 100, rowInTopLine: 0.5
        ))
        #expect(after.editorPosition(in: document) == position)
    }

    @Test func whatWasFoldedComesBack() throws {
        // Arrange
        let document = Self.document("<?php\nif ($a) {\n    b();\n}\n")
        document.highlight(transom.Language.withId("php"))
        let before: transom.DocumentView = transom.DocumentView.create(document)
        before.layoutViewport(0, 20, 0, 500)
        while document.needsParseJob() {
            let job: transom.ParseJob = document.startParseJob()
            job.run()
            document.finishParseJob(job)
            before.layoutViewport(0, 20, 0, 500)
        }
        before.foldAll()

        // Act. As in a record of the window, from now and from before there was folding.
        let record = try JSONEncoder().encode(before.editorPosition(in: document))
        let after: transom.DocumentView = transom.DocumentView.create(document)
        after.restore(try JSONDecoder().decode(EditorPosition.self, from: record), in: document)
        after.layoutViewport(0, 20, 0, 500)
        let old = #"{"anchor":{"line":1,"column":0},"head":{"line":1,"column":0},"topLine":0,"rowInTopLine":0}"#

        // Assert
        #expect(before.rowCount() == 4 && after.rowCount() == 4)
        #expect(try JSONDecoder().decode(EditorPosition.self, from: Data(old.utf8)).folded == nil)
    }

    @Test func aPositionPastTheEndIsMovedToTheNearest() {
        // Arrange
        let document = Self.document("one\r\ntwo")

        // Act
        let pastLine = document.offset(of: .init(line: 0, column: 99))
        let pastText = document.offset(of: .init(line: 99, column: 99))

        // Assert. Before the carriage return, and at the end of the text.
        #expect(pastLine.value == 3)
        #expect(pastText.value == 8)
    }

    @Test(arguments: [
        ("a.php", "PHP"), ("Dockerfile", "Dockerfile"), (".env.local", "Env"), ("x.TSX", "TSX"),
        ("notes", "Plain Text"),
    ])
    func aFileNameTellsTheLanguage(_ name: String, _ language: String) {
        #expect(transom.Language(ofFileAt: "/shop/" + name, Self.document("")).title == language)
    }
}
