import SampleChecks
import Testing
import TransomCore

struct HighlightingFromSwiftTests {
    /// The core's own tests check these on a Mac and on Linux. Here, they run in an iPhone simulator too.
    @Test func everySampleIsHighlightedAsExpected() {
        #expect(transom.samples.check("") == 0)
    }

    @Test func aFileIsParsedOnAnotherThread() async {
        // Arrange
        let document: transom.Document = transom.Document.create()
        document.setText("<?php\n$name = 'x';\n")
        document.highlight(.ofFile("a.php", document.firstLine()))
        let view: transom.DocumentView = transom.DocumentView.create(document)
        view.layoutViewport(0, 10, 0, 500)

        // Act
        while document.needsParseJob() {
            let handoff = Handoff(job: document.startParseJob())
            await Task.detached { handoff.job.run() }.value
            document.finishParseJob(handoff.job)
            view.layoutViewport(0, 10, 0, 500)
        }

        // Assert
        let fragment = view.fragment(1)
        let spans = UnsafeBufferPointer(start: fragment.styles, count: Int(fragment.styleCount))
        #expect(spans.first?.style == .Variable)
        #expect(spans.first?.length == 5)
    }
}

/// Safe to send, since nothing touches the job between handing it over and getting it back.
private struct Handoff: @unchecked Sendable {
    let job: transom.ParseJob
}
