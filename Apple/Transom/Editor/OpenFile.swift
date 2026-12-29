#if os(macOS)
import AppKit
import CxxStdlib
import os
import TransomCore
import TransomKit

/// A file open in a tab: its text on screen, and the link that keeps it and the runner's the same.
final class OpenFile {
    private static let logger = Logger(subsystem: "transom.app", category: "files")

    let runner: Runner
    let document: transom.Document
    private(set) var status: DocumentStatus
    /// Whether all of the text is here, so it can be edited.
    private(set) var isReady = false
    /// Whether any of it is.
    private(set) var hasText = false
    /// Called when the text changed other than by typing here.
    var onTextChange: (() -> Void)?
    /// Called when anything else about the file did.
    var onStatusChange: (() -> Void)?

    private(set) var link: DocumentLink?
    private var following: Task<Void, Never>?
    // Where to go once the text is here.
    private var startingPosition: EditorPosition?
    private let started = ContinuousClock.now

    init(path: String, on runner: Runner, at position: EditorPosition?) {
        self.runner = runner
        status = DocumentStatus(path: path)
        startingPosition = position
        document = transom.Document.create()
        following = Task { [weak self, client = runner.client] in
            let link = await client.open(path)
            if Task.isCancelled {
                await client.close(link)
                return
            }
            self?.link = link
            for await _ in link.updates {
                self?.update()
            }
        }
    }

    var path: String {
        status.path
    }

    var isUnsaved: Bool {
        status.state.unsaved || status.isWaiting
    }

    /// Where the cursor and the text are, or were left when the text hasn't come yet.
    var position: EditorPosition? {
        isReady ? document.editorPosition : startingPosition
    }

    /// Changes the text. Whatever has arrived from elsewhere is made to it first.
    func edit(_ change: (transom.Document) -> Void) {
        guard isReady, let link else {
            NSSound.beep()
            return
        }
        if !link.isTyping {
            take(link.startTyping())
        }
        change(document)
        finishTyping()
    }

    /// Changes the selection, which also commits what an input method was composing.
    func select(_ change: (transom.Document) -> Void) {
        change(document)
        finishTyping()
    }

    /// Ends what an input method is composing, so it can be saved.
    func commitComposing() {
        document.commitMarkedText()
        finishTyping()
    }

    func close() {
        if link?.isTyping == true {
            commitComposing()
        }
        following?.cancel()
        if let link {
            Task { [client = runner.client] in await client.close(link) }
        }
    }

    func openAgain() {
        if let link {
            Task { [client = runner.client] in await client.openAgain(link) }
        }
    }

    // While an input method is composing, everything typed is held back, and so are changes from
    // elsewhere, which would move the text under it.
    private func finishTyping() {
        guard let link, link.isTyping, !document.hasMarkedText() else {
            return
        }
        var changes: [Change] = []
        for index in 0 ..< document.pendingChangeCount() {
            let change = document.pendingChange(index)
            changes = Change.compose(changes, [Change(
                start: TransomKit.ByteOffset(Int(change.range.start.value)),
                end: TransomKit.ByteOffset(Int(change.range.end.value)),
                text: String(change.text)
            )])
        }
        document.clearPendingChanges()
        link.finishTyping(changes)
    }

    private func update() {
        guard let link else {
            return
        }
        if !link.isTyping {
            let arrivals = link.takeArrivals()
            if !arrivals.isEmpty {
                take(arrivals)
                onTextChange?()
            }
        }
        let newStatus = link.status
        if newStatus != status {
            status = newStatus
            onStatusChange?()
        }
    }

    private func take(_ arrivals: [TextArrival]) {
        for arrival in arrivals {
            switch arrival {
            case let .start(text):
                document.setText(std.string(text))
                hasText = true
                isReady = false
            case let .more(text):
                document.append(std.string(text))
            case .finish:
                document.readFormat()
                isReady = true
                let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
                Self.logger.info("opened a file in \(milliseconds, privacy: .public) ms")
                if let position = startingPosition {
                    document.restore(position)
                    startingPosition = nil
                }
            case let .changes(changes):
                for change in changes {
                    let range = transom.ByteRange(
                        start: transom.ByteOffset(value: Int64(change.start.bytes)),
                        end: transom.ByteOffset(value: Int64(change.end.bytes))
                    )
                    document.addArriving(range, std.string(change.text))
                }
                document.applyArriving()
            case let .replacement(text):
                document.replaceFromElsewhere(std.string(text))
            }
        }
    }
}
#endif
