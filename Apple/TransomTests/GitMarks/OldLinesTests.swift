import CxxStdlib
import Testing
@testable import Transom
import TransomCore

struct OldLinesTests {
    /// A text that's compared with another, as one is with the last commit.
    private func compared(_ text: String, with before: String) -> transom.Document {
        let document: transom.Document = transom.Document.create()
        document.setText(std.string(text))
        document.compareWith(transom.Rope.fromText(std.string(before)))
        let job: transom.CompareJob = document.startCompareJob()
        job.run()
        document.finishCompareJob(job)
        return document
    }

    private func oldLines(_ text: String, _ before: String) -> String {
        let document = compared(text, with: before)
        return OldLines(document.lineChange(0), in: document.comparedText(), language: transom.Language()).string
    }

    @Test func theOldLinesComeWithoutTheirLastEnding() {
        #expect(oldLines("a\nd\n", "a\nb 日本\nc\nd\n") == "b 日本\nc")
        #expect(oldLines("a\r\nd\r\n", "a\r\nb\r\nd\r\n") == "b")
        #expect(oldLines("a\nx", "a\nb") == "b")
        #expect(oldLines("a", "a\nb\nc") == "b\nc")
        #expect(oldLines("a\nnew\n", "a\n").isEmpty)
    }

    @Test func aChangeSaysWhatItIs() {
        #expect(compared("a\nnew\n", with: "a\n").lineChange(0).title == "Line 2 was added")
        #expect(compared("a\n", with: "a\nb\nc\n").lineChange(0).title == "2 lines were removed")
        #expect(compared("a\nB\nC\n", with: "a\nb\n").lineChange(0).title == "Lines 2–3 were changed")
    }
}
