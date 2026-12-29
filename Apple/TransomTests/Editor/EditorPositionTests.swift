import CxxStdlib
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
        let text = String(repeating: "日本 line\n", count: 200)
        let before = Self.document(text)
        before.restore(EditorPosition(
            anchor: .init(line: 120, column: 1), head: .init(line: 121, column: 4), topLine: 100, rowInTopLine: 0.5
        ))
        let position = before.editorPosition

        // Act
        let after = Self.document(text)
        after.restore(position)

        // Assert
        #expect(position == EditorPosition(
            anchor: .init(line: 120, column: 1), head: .init(line: 121, column: 4), topLine: 100, rowInTopLine: 0.5
        ))
        #expect(after.editorPosition == position)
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
        #expect(LanguageName.name(for: "/shop/" + name) == language)
    }
}
