#if os(macOS)
import AppKit
import os
import TransomCore
import TransomKit

/// Finds text in all of a project's files, and replaces it. What it found stays until something else is looked for.
final class ProjectSearch {
    enum Outcome: Equatable {
        case none
        case searching
        case found(isLimited: Bool)
        case replaced(matches: Int, files: Int)
        case badPattern
        case failed(String)
    }

    private static let logger = Logger(subsystem: "transom.app", category: "search")
    private static let afterTyping = Duration.milliseconds(150)

    let project: OpenProject
    var settings = SearchSettings()
    private(set) var results: SearchResults
    private(set) var outcome = Outcome.none
    /// Called when there are other results, or they're counted another way.
    var onChange: (() -> Void)?
    /// Called when the lines of a file's matches say something else.
    var onTextChange: ((SearchedFile) -> Void)?

    private var searching: Task<Void, Never>?
    private var searched: TextSearch?
    private var leftOut: SearchResults.LeftOut = []
    // What to do with the results of the search that's being made, if it finishes.
    private var whenFound: (() -> Void)?
    // Sent again after a lost connection, it's made only once.
    private var lastTried: ChangeTogether?
    private(set) var isReplacing = false
    private var isReadDue: [ObjectIdentifier: Task<Void, Never>] = [:]

    init(in project: OpenProject) {
        self.project = project
        results = SearchResults(inProjectAt: project.project.path)
    }

    // MARK: Searching

    /// Whether what's listed is all there is for what's typed now.
    var isCurrent: Bool {
        guard searched == settings.search(in: project.project.id) else {
            return false
        }
        return switch outcome {
        case .found, .replaced: true
        default: false
        }
    }

    func typed() {
        search(after: Self.afterTyping)
    }

    /// Looks again. The matches that weren't to be replaced still aren't.
    func search(after delay: Duration = .zero) {
        searching?.cancel()
        whenFound = nil
        guard let search = settings.search(in: project.project.id) else {
            searched = nil
            show(SearchResults(inProjectAt: project.project.path), .none)
            return
        }
        if !looksForTheSame(search) {
            leftOut = []
        } else if outcome != .searching {
            leftOut = results.leavingOut
        }
        let arriving = SearchResults(inProjectAt: project.project.path, leavingOut: leftOut)
        searching = Task { [weak self, client = project.runner.client] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else {
                return
            }
            searched = search
            outcome = .searching
            let started = ContinuousClock.now
            do {
                for try await step in client.search(search) where !Task.isCancelled {
                    take(step, in: arriving, after: ContinuousClock.now - started)
                }
            } catch {
                if !Task.isCancelled {
                    failed(error)
                }
            }
        }
    }

    /// Whether it would find what's listed, whatever that would be replaced with.
    private func looksForTheSame(_ search: TextSearch) -> Bool {
        var last = searched
        last?.replacement = search.replacement
        return last == search
    }

    private func take(_ step: TextSearchStep, in arriving: SearchResults, after duration: Duration) {
        let milliseconds = Int(duration / .milliseconds(1))
        // Until something is found, what was found before stays, so the list doesn't flicker.
        switch step {
        case let .found(files):
            if arriving.files.isEmpty {
                Self.logger.info("found the first text in \(milliseconds, privacy: .public) ms")
            }
            arriving.add(files)
            for file in files {
                readSoon(arriving.file(at: file.path))
            }
            show(arriving, .searching)
        case let .finished(result):
            Self.logger.info("""
            found \(result.matches, privacy: .public) matches in \(result.files, privacy: .public) files \
            in \(milliseconds, privacy: .public) ms
            """)
            show(arriving, .found(isLimited: result.limited))
            whenFound.take()?()
        }
    }

    private func failed(_ error: any Error) {
        let outcome: Outcome = (error as? RunnerError)?.code == .badPattern
            ? .badPattern : .failed(FailureText.text(for: error, on: project.runner))
        whenFound = nil
        show(SearchResults(inProjectAt: project.project.path), outcome)
    }

    private func show(_ results: SearchResults, _ outcome: Outcome) {
        self.results = results
        self.outcome = outcome
        onChange?()
    }

    func stop() {
        searching?.cancel()
    }

    // MARK: Following the text

    /// Takes note of changes to an open file, so its matches stay with their text.
    func changed(_ file: OpenFile, _ changes: [Change]) {
        if let searched = results.file(at: file.path) {
            searched.follow(changes)
            readSoon(searched)
        }
    }

    /// Once typing pauses, since it never waits for this.
    private func readSoon(_ searched: SearchedFile?) {
        guard let searched, let file = openFile(at: searched.path), file.isReady else {
            return
        }
        let id = ObjectIdentifier(searched)
        isReadDue[id]?.cancel()
        // The text is still there when its last tab closes first.
        isReadDue[id] = Task { [weak self, document = file.document] in
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled {
                self?.read(searched, from: document)
            }
        }
    }

    private func read(_ searched: SearchedFile, from document: transom.Document) {
        isReadDue[ObjectIdentifier(searched)] = nil
        searched.read(document.reading)
        onTextChange?(searched)
    }

    private func openFile(at path: String) -> OpenFile? {
        project.runner.files.all.first { $0.path.utf8.elementsEqual(path.utf8) }
    }

    /// Where a match is in its file's text as it is now.
    func place(of match: SearchMatch, in file: SearchedFile, _ open: OpenFile) -> TextMatch {
        // What its line said is older than where it is.
        if isReadDue[ObjectIdentifier(file)] != nil {
            return match.now
        }
        let found = open.document.finding(match.now)
        if found.lineStart != match.now.lineStart {
            file.read { open.document.shifting($0, asFrom: match.now, to: found) }
            onTextChange?(file)
        }
        return found
    }

    // MARK: Replacing

    var canReplace: Bool {
        settings.isReplacing && isCurrent && !isReplacing && results.chosen.matches > 0
    }

    /// Replaces the chosen matches in every file, or in none, and saves the files.
    ///
    /// `isSecondTry` is for after a new search has found the same.
    func replaceChosen(over window: NSWindow?, isSecondTry: Bool = false) {
        let changes = results.changes
        guard canReplace, !changes.isEmpty else {
            NSSound.beep()
            return
        }
        for change in changes {
            openFile(at: change.path)?.commitComposing()
        }
        var request = ChangeTogether(groupID: UUID().uuidString, files: changes, save: true)
        if let lastTried, lastTried.files == request.files {
            request = lastTried
        }
        lastTried = request
        let replacing = GroupReplacement(request, in: project)
        isReplacing = true
        onChange?()
        Task {
            do {
                let changed: ChangedTogether = try await project.runner.client.request(
                    "documents/changeTogether", request
                )
                lastTried = nil
                isReplacing = false
                replaced(replacing, changed, over: window)
            } catch {
                isReplacing = false
                replacing.forget()
                notReplaced(error, over: window, isSecondTry: isSecondTry)
            }
        }
    }

    private func replaced(_ replacing: GroupReplacement, _ changed: ChangedTogether, over window: NSWindow?) {
        let made = replacing.request.files
        results.replaced(made, as: changed) { openFile(at: $0)?.link != nil }
        show(results, .replaced(matches: made.reduce(0) { $0 + $1.changes.count }, files: made.count))
        replacing.registerUndo()
        let unsaved = changed.files.filter { $0.error != nil }
        if let first = unsaved.first, let error = first.error {
            let title = unsaved.count == 1
                ? String(localized: "“\(first.path.lastPathComponent)” was changed, and couldn’t be saved")
                : String(localized: "\(unsaved.count) files were changed, and couldn’t be saved")
            FailureAlert.show(title, error, on: project.runner, over: window)
        }
    }

    /// Lists what was replaced again, once it's back.
    func searchAgain() {
        if settings.search(in: project.project.id) != nil {
            search()
        }
    }

    private func notReplaced(_ error: any Error, over window: NSWindow?, isSecondTry: Bool) {
        onChange?()
        guard let outdated = (error as? RunnerError)?.outdatedPaths, let first = outdated.first else {
            if error is NotConnected {
                FailureAlert.show(String(localized: "The connection was lost while replacing"), String(localized: """
                The files may have been changed already. Replace again once \(project.runner.name) is back, and \
                nothing is replaced twice.
                """), over: window)
            } else {
                FailureAlert.show(
                    String(localized: "Nothing was replaced"), error, on: project.runner, over: window
                )
            }
            return
        }
        lastTried = nil
        for file in results.files where isReadDue[ObjectIdentifier(file)] != nil {
            openFile(at: file.path).map { read(file, from: $0.document) }
        }
        // Whoever edited one of them just now doesn't have to hear of it, when every match is still the same.
        let shown = results.shown
        search()
        whenFound = { [weak self] in
            guard let self else {
                return
            }
            if !isSecondTry, results.shown == shown {
                replaceChosen(over: window, isSecondTry: true)
            } else {
                sayChanged(outdated, first, over: window)
            }
        }
    }
}

extension ProjectSearch {
    /// Says why nothing was replaced, once the results are new.
    private func sayChanged(_ outdated: [String], _ first: String, over window: NSWindow?) {
        let title = String(localized: "Nothing was replaced")
        if let conflicted = project.conflictedPaths.first(where: outdated.contains) {
            FailureAlert.show(title, String(localized: """
            “\(conflicted.lastPathComponent)” was changed in two places. Open it, choose what to keep, and then \
            replace again.
            """), over: window)
            return
        }
        let text = outdated.count == 1
            ? String(localized: """
            “\(first.lastPathComponent)” has changed since the search. The results are new now, so look at them, and \
            then replace again.
            """)
            : String(localized: """
            \(outdated.count) files have changed since the search. The results are new now, so look at them, and then \
            replace again.
            """)
        FailureAlert.show(title, text, over: window)
    }
}
#endif
