#if os(macOS)
import os
import TransomCore
import TransomKit

/// Has a file compared with its text in the last commit.
final class LastCommit {
    private static let logger = Logger(subsystem: "transom.app", category: "git")

    private let document: transom.Document
    private var asking: Task<Void, Never>?
    /// Whether the file isn't in it, and isn't ignored either.
    private(set) var isNew = false

    init(of document: transom.Document) {
        self.document = document
    }

    /// Asks the runner for the text, and calls `show` when the marks may be different. Without a connection, the
    /// next one asks again.
    func read(_ path: String, from client: RunnerClient, then show: @escaping () -> Void) {
        asking?.cancel()
        asking = Task { [weak self, document] in
            guard let answer: CommittedText = try? await client.request("git/committed", PathReference(path: path)),
                  !Task.isCancelled, let self else {
                return
            }
            let wasNew = isNew
            isNew = answer.state == "new"
            guard let text = answer.text else {
                if document.isComparing() || wasNew != isNew {
                    document.stopComparing()
                    show()
                }
                return
            }
            let before = await Self.made(from: text)
            if !Task.isCancelled {
                document.compareWith(before.rope)
                show()
            }
        }
    }

    /// Takes back what was asked, when the text is about to be another one.
    func stop() {
        asking?.cancel()
    }

    @concurrent
    private static func made(from text: String) async -> DocumentText {
        DocumentText(text)
    }

    /// Call after laying out, since typing is what finds out whether there's a job.
    func compareIfNeeded(then show: @escaping () -> Void) {
        guard document.needsCompareJob() else {
            return
        }
        let handoff = Handoff(job: document.startCompareJob())
        let started = ContinuousClock.now
        Task {
            await Self.run(handoff)
            document.finishCompareJob(handoff.job)
            let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
            Self.logger.info("compared a file with the last commit in \(milliseconds, privacy: .public) ms")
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
    let job: transom.CompareJob
}

extension OpenFile {
    /// Whether Git has nothing of it yet, and doesn't ignore it.
    var isNewToGit: Bool {
        lastCommit.isNew
    }

    /// Marks what's changed since the last commit, once all of the text is here.
    func readLastCommit() {
        if isReady, !isScratch {
            lastCommit.read(path, from: runner.client) { [weak self] in
                self?.showText()
            }
        }
    }

    func compareIfNeeded() {
        lastCommit.compareIfNeeded { [weak self] in
            self?.showText()
        }
    }

    /// Asks for all that the runner only goes on telling to a connection that asked.
    func askAgain() {
        readEditorConfig()
        readLastCommit()
    }
}
#endif
