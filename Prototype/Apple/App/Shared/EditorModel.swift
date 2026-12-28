import CxxStdlib
import Foundation
import TransomCore

/// A document, and the background work its highlighting needs.
final class EditorModel {
    let document: transom.Document
    var onHighlightingChange: () -> Void = {}

    init() {
        document = transom.Document.create()
    }

    func open(path: String, wrapWidth: Double = 0) -> Bool {
        let language: transom.Language = path.hasSuffix(".php") ? .Php : .PlainText
        let isOpen = document.openFile(std.string(path), language)
        parseInBackgroundIfNeeded()
        return isOpen
    }

    func parseInBackgroundIfNeeded() {
        guard document.needsBackgroundParse() else { return }
        let job = ParseJobHandoff(job: document.startBackgroundParse())
        let revision = document.revision()
        Task {
            await Self.run(job)
            document.finishBackgroundParse(job.job)
            Log.highlighting.debug("Parsed in the background, \(self.document.revision() - revision) edits behind")
            onHighlightingChange()
            parseInBackgroundIfNeeded()
        }
    }

    @concurrent
    private static func run(_ job: ParseJobHandoff) async {
        let pointer = job.job
        pointer.pointee.run()
    }
}

/// Safe to send because the main actor doesn't touch a job between starting and finishing it.
private nonisolated struct ParseJobHandoff: @unchecked Sendable {
    let job: transom.ParseJobPointer
}
