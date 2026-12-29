#if os(macOS)
import os
import TransomCore

/// Runs the parsing that would take too long between two frames, as for a file that was just opened.
final class BackgroundParsing {
    private static let logger = Logger(subsystem: "transom.app", category: "highlighting")

    private let document: transom.Document

    init(of document: transom.Document) {
        self.document = document
    }

    /// Call after laying out, which is what finds out whether there's any to do.
    func startIfNeeded(then show: @escaping () -> Void) {
        guard document.needsParseJob() else {
            return
        }
        let handoff = Handoff(job: document.startParseJob())
        let started = ContinuousClock.now
        Task {
            await Self.run(handoff)
            document.finishParseJob(handoff.job)
            let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
            Self.logger.info("parsed a file in the background in \(milliseconds, privacy: .public) ms")
            show()
        }
    }

    @concurrent
    private static func run(_ handoff: Handoff) async {
        handoff.job.run()
    }
}

/// Safe to send, since the main actor doesn't touch a job between starting and finishing it.
private nonisolated struct Handoff: @unchecked Sendable {
    let job: transom.ParseJob
}
#endif
