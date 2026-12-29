import Testing
import TransomCore

struct DocumentFromSwiftTests {
    @Test func whatsTypedCanBeSentOn() {
        // Arrange
        let document: transom.Document = transom.Document.create()
        document.setText("one\n")
        let end = transom.ByteOffset(value: 3)
        document.setSelection(end, end)

        // Act
        document.insertText("日本")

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

        // Act
        document.layoutViewport(0, 10, 0, 500)

        // Assert
        #expect(document.fragmentCount() == 2)
        let fragment = document.fragment(1)
        let units = UnsafeBufferPointer(start: fragment.text, count: Int(fragment.textLength))
        #expect(String(decoding: units, as: Swift.UTF16.self) == "two")
    }
}
