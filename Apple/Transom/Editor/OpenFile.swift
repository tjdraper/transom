#if os(macOS)
import AppKit
import CxxStdlib
import os
import TransomCore
import TransomKit

/// An open file: its text, which every tab that shows it shares, and the link that keeps it and the
/// runner's the same.
final class OpenFile {
    private static let logger = Logger(subsystem: "transom.app", category: "files")

    let runner: Runner
    let document: transom.Document
    private(set) var status: DocumentStatus
    /// Whether all of the text is here, so it can be edited.
    private(set) var isReady = false
    /// Whether any of it is.
    private(set) var hasText = false
    /// Every tab that shows it, in any window and any of the runner's projects.
    private(set) var tabs: [FileTab] = []

    private(set) var link: DocumentLink?
    private let parsing: BackgroundParsing
    // What its language was set to by hand, which its name then has no say in.
    private var chosenLanguage: transom.Language?
    private var following: Task<Void, Never>?
    private let started = ContinuousClock.now

    init(path: String, on runner: Runner) {
        self.runner = runner
        status = DocumentStatus(path: path)
        document = transom.Document.create()
        parsing = BackgroundParsing(of: document)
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

    func join(_ tab: FileTab) {
        tabs.append(tab)
    }

    /// Closes the file with its last tab.
    func leave(_ tab: FileTab) {
        commitComposing()
        tabs.removeAll { $0 === tab }
        if tabs.isEmpty {
            close()
        }
    }

    /// Shows what changed in every editor that has the file, apart from one that already does.
    func showText(except editor: EditorView? = nil) {
        for tab in tabs where editor == nil || tab.editor !== editor {
            tab.textChanged()
        }
    }

    // MARK: Highlighting

    func highlight(as language: transom.Language) {
        chosenLanguage = language
        highlight()
        showText()
    }

    private func highlight() {
        document.highlight(chosenLanguage ?? transom.Language(ofFileAt: path, document))
    }

    func parseIfNeeded() {
        parsing.startIfNeeded { [weak self] in
            self?.showText()
        }
    }

    // MARK: Editing

    /// Changes the text. Whatever has arrived from elsewhere is made to it first.
    func edit(_ change: () -> Void) {
        guard isReady, let link else {
            NSSound.beep()
            return
        }
        if !link.isTyping {
            take(link.startTyping())
        }
        change()
        finishTyping()
    }

    /// Changes the selection, which also commits what an input method was composing.
    func select(_ change: () -> Void) {
        let wasComposing = document.isComposing()
        change()
        finishTyping()
        if wasComposing {
            showText()
        }
    }

    /// Ends what an input method is composing, so it can be saved.
    func commitComposing() {
        select { document.commitMarkedText() }
    }

    private func close() {
        runner.files.closed(self)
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
        guard let link, link.isTyping, !document.isComposing() else {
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
                showText()
            }
        }
        let newStatus = link.status
        if newStatus != status {
            let isRenamed = newStatus.path.lastPathComponent != path.lastPathComponent
            status = newStatus
            if isRenamed, isReady, chosenLanguage == nil {
                highlight()
                showText()
            }
            if let same = newStatus.sameAs {
                runner.files.join(self, to: same)
                return
            }
            for tab in tabs {
                tab.statusChanged()
            }
            showSaveRefusal()
        }
    }

    private var shownRefusal: RunnerError?

    private func showSaveRefusal() {
        if let refusal = status.saveRefusal, refusal != shownRefusal {
            let title = String(localized: "“\(path.lastPathComponent)” couldn’t be saved")
            FailureAlert.show(title, refusal, over: tabs.first(where: \.isInFront)?.window)
        }
        shownRefusal = status.saveRefusal
    }

    private func take(_ arrivals: [TextArrival]) {
        for arrival in arrivals {
            switch arrival {
            case let .start(text):
                for tab in tabs {
                    tab.keepPosition()
                }
                document.setText(std.string(text))
                hasText = true
                isReady = false
            case let .more(text):
                document.append(std.string(text))
            case .finish:
                document.readFormat()
                highlight()
                isReady = true
                let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
                Self.logger.info("opened a file in \(milliseconds, privacy: .public) ms")
                for tab in tabs {
                    tab.restorePosition()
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
