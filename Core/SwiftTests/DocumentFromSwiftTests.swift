import Testing
import TransomCore

struct DocumentFromSwiftTests {
    @Test func whatsTypedCanBeSentOn() {
        // Arrange
        let document: transom.Document = transom.Document.create()
        document.setText("one\n")
        let view: transom.DocumentView = transom.DocumentView.create(document)
        let end = transom.ByteOffset(value: 3)
        view.setSelection(end, end)

        // Act
        view.insertText("日本")

        // Assert
        #expect(String(document.string()) == "one日本\n")
        #expect(document.pendingChangeCount() == 1)
        let change = document.pendingChange(0)
        #expect(change.range.start == end)
        #expect(String(change.text) == "日本")
    }

    @Test func fragmentsPointAtTheirText() {
        // Arrange
        let document: transom.Document = transom.Document.create()
        document.setText("one\ntwo")
        let view: transom.DocumentView = transom.DocumentView.create(document)

        // Act
        view.layoutViewport(0, 10, 0, 500)

        // Assert
        #expect(view.fragmentCount() == 2)
        let fragment = view.fragment(1)
        let units = UnsafeBufferPointer(start: fragment.text, count: Int(fragment.textLength))
        #expect(String(decoding: units, as: Swift.UTF16.self) == "two")
    }
}
