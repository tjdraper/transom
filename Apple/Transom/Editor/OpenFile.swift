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
    /// How large a file is that can't be read between two frames.
    private static let largeToRead = 4 << 20
    private static let preparingAtMost = 5

    let runner: Runner
    let document: transom.Document
    private(set) var status: DocumentStatus
    /// Whether all of the text is here, so it can be edited.
    private(set) var isReady = false
    /// Whether any of it is.
    private(set) var hasText = false
    /// Every tab that shows it, in any window and any of the runner's projects.
    private(set) var tabs: [FileTab] = []

    /// Whether it's taking long enough to open for that to be shown.
    private(set) var isSlow = false
    /// Why it isn't open, if the runner or this Mac refused it.
    var refusal: OpeningRefusal?
    /// What it is instead, when it isn't text.
    var picture: Picture?

    /// The requests of commands that go on once it's closed, such as Git's for a commit's message.
    var commands: [String] = []
    /// Whether someone has said what to do with its unsaved edits, for those commands, since it was last typed in.
    var isDecided = false

    /// Whether a choice about its conflicts is on its way to the runner.
    var isSettling = false

    /// The replacement in many files that made the last change to its text.
    private(set) var lastReplacement: GroupReplacement?

    private(set) var link: DocumentLink?
    private let parsing: BackgroundParsing
    let lastCommit: LastCommit
    // What its language was set to by hand, which its name then has no say in.
    private(set) var chosenLanguage: transom.Language?
    private var editorConfig = transom.EditorConfigSettings()
    // What the text itself uses, for whatever its `.editorconfig` files don't say.
    private var foundIndentation = transom.Indentation()
    // Chosen by hand, which nothing else then changes.
    private var chosenIndentation: transom.Indentation?
    private var hasChosenEncoding = false
    private var hasTyped = false
    private var following: Task<Void, Never>?
    var started = ContinuousClock.now

    /// `isAsked` is for a file that a person has said to open, however large it is.
    init(path: String, on runner: Runner, isAsked: Bool) {
        self.runner = runner
        status = DocumentStatus(path: path)
        document = transom.Document.create()
        parsing = BackgroundParsing(of: document)
        lastCommit = LastCommit(of: document)
        let most = LargeFiles.most(withOpen: runner.files.size)
        let largest = isAsked ? most : min(most, LargeFiles.askedOver)
        following = Task { [weak self, client = runner.client] in
            let link = await client.open(path, largest: largest)
            if Task.isCancelled {
                await client.close(link)
                return
            }
            self?.link = link
            for await _ in link.updates {
                self?.update()
            }
        }
        readEditorConfig()
        Task { [weak self] in
            // A file that's here before anyone could read it only makes the status bar flicker.
            try? await Task.sleep(for: .milliseconds(300))
            self?.isSlow = true
            self?.tellTabs()
        }
    }

    /// How many bytes of text it has, or will have.
    var size: Int {
        Int(document.byteCount())
    }

    var path: String {
        status.path
    }

    /// Never for a scratch file, which is kept as it is without being saved.
    var isUnsaved: Bool {
        !isScratch && (status.state.unsaved || status.isWaiting)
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

    // MARK: EditorConfig

    /// Asks the runner for the `.editorconfig` files that cover this one. Without a connection, the next
    /// one asks again.
    func readEditorConfig() {
        let asked = path
        Task { [weak self, client = runner.client] in
            guard let found: EditorConfigFiles = try? await client.request(
                "editorConfig/read", PathReference(path: asked)
            ), let self, asked == path else {
                return
            }
            var config = transom.EditorConfig()
            for file in found.files {
                config.addFile(std.string(file.path), std.string(file.text))
            }
            editorConfig = config.settings(std.string(asked))
            applyEditorConfig()
            showText()
        }
    }

    fileprivate func applyEditorConfig() {
        guard isReady else {
            return
        }
        document.setIndentation(chosenIndentation ?? editorConfig.indentation(foundIndentation))
        // An empty file has no line endings of its own yet.
        if editorConfig.hasLineEnding(), document.lines() == 1, !document.isComposing() {
            document.convertLineEndings(editorConfig.lineEnding(document.lineEnding()))
        }
    }

    /// Where the ruler goes, or nil when its `.editorconfig` files say that lines can be any length.
    func rulerColumn(orElse column: Int) -> Int? {
        let found = Int(editorConfig.maxLineLength(Int32(column)))
        return found > 0 ? found : nil
    }

    func setIndentation(_ indentation: transom.Indentation) {
        chosenIndentation = indentation
        applyEditorConfig()
        showText()
    }

    func setEncoding(_ encoding: String, reread: Bool) async throws {
        guard let link else {
            return
        }
        try await runner.client.setEncoding(encoding, reread: reread, of: link)
        hasChosenEncoding = true
    }

    /// Makes the text as its `.editorconfig` files say it should be saved. A file that nobody has edited
    /// is left as it is.
    func prepareToSave() async -> DocumentToSave? {
        commitComposing()
        guard let link else {
            return nil
        }
        guard isReady, isUnsaved || isScratch || hasTyped else {
            return DocumentToSave(link)
        }
        var encoding = ""
        var isPrepared = false
        for attempt in 0 ..< Self.preparingAtMost where !isPrepared {
            let reading = SaveReading(
                text: DocumentText(document.currentText()), settings: editorConfig, encoding: status.state.encoding
            )
            // Reading a large file takes longer than a frame. Someone can type meanwhile, and then it's read
            // again, though not for as long as they do.
            let isApart = size > Self.largeToRead && attempt < Self.preparingAtMost - 1
            let found = isApart ? await reading.doneApart() : reading.done()
            edit { isPrepared = document.prepareToSave(found.scan) }
            encoding = String(found.encoding)
        }
        showText()
        hasTyped = false
        return DocumentToSave(link, encoding: hasChosenEncoding || encoding.isEmpty ? nil : encoding)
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
        picture?.stop()
        tellCommands()
        following?.cancel()
        if let link {
            Task { [client = runner.client] in await client.close(link) }
        }
    }

    // While an input method is composing, everything typed is held back, and so are changes from
    // elsewhere, which would move the text under it.
    private func finishTyping() {
        guard let link, link.isTyping, !document.isComposing() else {
            return
        }
        let changes = Change.composeInOrder((0 ..< document.pendingChangeCount()).map { index in
            let change = document.pendingChange(index)
            return Change(
                start: TransomKit.ByteOffset(Int(change.range.start.value)),
                end: TransomKit.ByteOffset(Int(change.range.end.value)),
                text: String(change.text)
            )
        })
        document.clearPendingChanges()
        if !changes.isEmpty {
            hasTyped = true
            isDecided = false
            lastReplacement = nil
            ProjectWindows.shared.changed(self, changes)
        }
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
            let isMoved = newStatus.path != path
            let isRefusalNew = newStatus.refusal != status.refusal
            status = newStatus
            if isRefusalNew {
                takeRefusal()
            }
            if isMoved {
                askAgain()
            }
            if isRenamed, isReady, chosenLanguage == nil {
                highlight()
                showText()
            }
            if let same = newStatus.sameAs {
                runner.files.join(self, to: same)
                return
            }
            tellTabs()
            showSaveRefusal()
        }
    }

    private var shownRefusal: RunnerError?

    private func showSaveRefusal() {
        if let refusal = status.saveRefusal, refusal != shownRefusal {
            let title = String(localized: "“\(path.lastPathComponent)” couldn’t be saved")
            FailureAlert.show(title, refusal, on: runner, over: tabs.first(where: \.isInFront)?.window)
        }
        shownRefusal = status.saveRefusal
    }
}

// MARK: - What arrives

extension OpenFile {
    fileprivate func take(_ arrivals: [TextArrival]) {
        for arrival in arrivals {
            switch arrival {
            case let .start(text):
                tabs.forEach { $0.keepPosition() }
                lastCommit.stop()
                document.showText(text.rope)
                hasText = true
                isReady = false
                tabs.forEach { $0.showPosition() }
            case let .more(text, arrived):
                document.takeArrived(text.rope, transom.ByteRange(start: arrived.lowerBound, end: arrived.upperBound))
            case .finish:
                isReady = true
                lastReplacement = ProjectWindows.shared.replacement(in: self)
                readFormat()
                readLastCommit()
                let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
                Self.logger.info("opened a file in \(milliseconds, privacy: .public) ms")
                tabs.forEach { $0.restorePosition() }
            case let .changes(changes): make(changes)
            case let .replacement(text):
                document.replaceFromElsewhere(text.rope)
                lastReplacement = nil
            }
        }
    }

    private func make(_ changes: [Change]) {
        let wasEmpty = document.byteCount() == 0
        for change in changes {
            let range = transom.ByteRange(start: change.start, end: change.end)
            document.addArriving(range, std.string(change.text))
        }
        document.applyArriving()
        lastReplacement = ProjectWindows.shared.replacement(in: self, that: changes)
        ProjectWindows.shared.changed(self, changes)
        if wasEmpty {
            readFormat()
        }
    }

    /// Takes the indentation, line endings, and language from the text, once there's some.
    private func readFormat() {
        document.readFormat()
        foundIndentation = document.indentation()
        highlight()
        applyEditorConfig()
    }
}

// MARK: - Highlighting

extension OpenFile {
    func highlight(as language: transom.Language) {
        chosenLanguage = language
        highlight()
        showText()
    }

    fileprivate func highlight() {
        let before = String(document.language().id())
        document.highlight(chosenLanguage ?? transom.Language(ofFileAt: path, document))
        if String(document.language().id()) != before {
            // Some shortcuts are only for one language.
            MainMenu.showShortcuts(in: .active)
        }
    }

    func parseIfNeeded() {
        parsing.startIfNeeded { [weak self] in
            self?.showText()
        }
    }
}
#endif
