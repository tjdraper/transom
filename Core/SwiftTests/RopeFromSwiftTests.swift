import Testing
import TransomCore

/// The app calls the core from Swift, which can't use everything C++ offers.
struct RopeFromSwiftTests {
    @Test func textSurvivesTheTrip() {
        let text = "<?php\r\necho '日本語 👩‍👩‍👧';\n"
        let rope = transom.Rope.fromText(std.string(text))

        #expect(String(rope.string()) == text)
        #expect(rope.lineCount() == 3)
        #expect(rope.metrics().utf16Units == Int64(text.utf16.count))
    }

    @Test func anEditLeavesTheOldVersionAlone() {
        let before = transom.Rope.fromText("one two")
        let range = transom.ByteRange(start: transom.ByteOffset(value: 0), end: transom.ByteOffset(value: 3))
        let after = before.replacing(range, transom.Rope.fromText("1"))

        #expect(String(after.string()) == "1 two")
        #expect(String(before.string()) == "one two")
        #expect(after.endOffset() == transom.ByteOffset(value: 5))
    }
}
