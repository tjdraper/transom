#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Finding and replacing in one editor. The search itself runs apart from the main thread, and what's asked for
/// meanwhile is done once it has an answer.
final class EditorFinding: Finding {
    /// Only what's on one line, and isn't a whole minified file, is taken from the text as what to look for.
    private static let longestTaken: Int64 = 1000

    private unowned let editor: EditorView
    private(set) var bar: FindBar?
    private var running: Search?
    private var waiting: [() -> Void] = []
    private var lastDuration = Duration.zero
    // Where the cursor was when the text to find was first typed, which is where looking for it starts.
    private var origin = transom.ByteOffset()
    private var hasStartedOver = false
    // How many were just replaced, which says more than that none are left.
    private var replaced: Int64?

    init(of editor: EditorView) {
        self.editor = editor
    }

    private var textView: transom.DocumentView {
        editor.canvas.textView
    }

    private var last: LastSearch {
        .shared
    }

    // MARK: The bar

    func open(replacing: Bool) {
        takeSelection()
        let bar = bar ?? makeBar()
        bar.showsReplacement = replacing || bar.showsReplacement
        editor.needsLayout = true
        editor.layoutSubtreeIfNeeded()
        showQuery()
        bar.focus(onReplacement: replacing && !last.text.isEmpty)
        search(goingToFirst: false)
    }

    func close() {
        guard let bar else {
            return
        }
        last.share()
        self.bar = nil
        bar.removeFromSuperview()
        stop()
        textView.searchInSelections(false)
        textView.search(transom.SearchQuery())
        editor.canvas.surface.showsMatches = false
        editor.needsLayout = true
        editor.window?.makeFirstResponder(editor.canvas)
    }

    private func makeBar() -> FindBar {
        let bar = FindBar(finding: self)
        self.bar = bar
        editor.addSubview(bar)
        editor.canvas.surface.showsMatches = true
        return bar
    }

    private func showQuery() {
        bar?.show(last, isInSelection: textView.searchesInSelections())
    }

    /// Looks for the text that's selected, or in it when it's more than a line.
    private func takeSelection() {
        let document = editor.canvas.document
        let spans = (0 ..< textView.selectionCount()).map(textView.selection)
        origin = spans.map { min($0.anchor, $0.head) }.min() ?? origin
        if spans.contains(where: { !(document.lineOf($0.anchor) == document.lineOf($0.head)) }) {
            textView.searchInSelections(true)
        } else if !useSelection() {
            last.takeShared()
        }
    }

    var canUseSelection: Bool {
        !textView.copiesWholeLines()
    }

    @discardableResult
    func useSelection() -> Bool {
        guard let selectedText else {
            return false
        }
        last.use(selectedText)
        last.share()
        return true
    }

    func becomeActive() {
        editor.onFocus?()
    }

    // MARK: Searching

    func setText(_ text: String) {
        last.text = text
        search(goingToFirst: true)
    }

    func toggle(_ option: LastSearch.Option) {
        if option == .selection {
            textView.searchInSelections(!textView.searchesInSelections())
        } else {
            last.options.formSymmetricDifference([option])
        }
        showQuery()
        search(goingToFirst: option != .selection)
    }

    func isOn(_ option: LastSearch.Option) -> Bool {
        option == .selection ? textView.searchesInSelections() : last.options.contains(option)
    }

    private func search(goingToFirst: Bool) {
        stop()
        hasStartedOver = false
        replaced = nil
        textView.search(last.query)
        if goingToFirst {
            whenFound { [weak self] in
                self?.goToFirst()
            }
        }
        editor.refresh()
    }

    private func goToFirst() {
        guard textView.matchCount() > 0 else {
            return
        }
        go { $0.goToMatchFrom(origin) }
        hasStartedOver = false
    }

    private func stop() {
        running?.job.stop()
        running = nil
        waiting = []
    }

    /// Does something once what's found is about the text as it is now.
    private func whenFound(_ action: @escaping () -> Void) {
        if running == nil, !textView.needsSearchJob() {
            action()
        } else {
            waiting.append(action)
            startIfNeeded()
        }
    }

    /// Call after laying out, since that comes after every change.
    func startIfNeeded() {
        guard running == nil, textView.needsSearchJob(), editor.canvas.file.isReady else {
            showCount()
            return
        }
        // Without a bar, nobody sees what's found until they ask for the next one.
        guard bar != nil || !waiting.isEmpty else {
            return
        }
        let search = Search(job: textView.startSearchJob())
        running = search
        showCount()
        // A search that takes long mustn't start over at every key.
        let delay = waiting.isEmpty && lastDuration > .milliseconds(100) ? min(lastDuration, .seconds(1)) : .zero
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            let started = ContinuousClock.now
            await search.run()
            self?.finish(search, after: ContinuousClock.now - started)
        }
    }

    private func finish(_ search: Search, after duration: Duration) {
        guard running === search else {
            return
        }
        running = nil
        lastDuration = duration
        textView.finishSearchJob(search.job)
        if !textView.needsSearchJob() {
            let actions = waiting
            waiting = []
            actions.forEach { $0() }
        }
        editor.refresh()
    }

    private func showCount() {
        guard let bar else {
            return
        }
        let problem = String(textView.searchProblem())
        let count = textView.matchCount()
        let selected = textView.selectedMatch()
        if !problem.isEmpty {
            bar.showResult(String(localized: "Not a valid pattern"), isProblem: true, details: problem)
        } else if last.text.isEmpty || (count == 0 && (running != nil || textView.needsSearchJob())) {
            bar.showResult("")
        } else if let replaced, count == 0 || selected < 0 {
            bar.showResult(String(localized: "\(replaced.formatted()) replaced"))
        } else if count == 0 {
            bar.showResult(String(localized: "Not found"), isProblem: true)
        } else {
            let all = count.formatted() + (textView.hasMoreMatches() ? "+" : "")
            let place = selected < 0 ? String(localized: "\(all) found")
                : String(localized: "\((selected + 1).formatted()) of \(all)")
            bar.showResult(hasStartedOver ? String(localized: "\(place), started over") : place)
        }
    }

    // MARK: Going through what's found

    func goToNext(isBackward: Bool) {
        if last.text.isEmpty {
            last.takeShared()
        }
        guard !last.text.isEmpty else {
            NSSound.beep()
            return
        }
        last.share()
        textView.search(last.query)
        whenFound { [weak self] in
            self?.go { $0.goToMatch(isBackward) }
        }
    }

    private func go(_ move: (transom.DocumentView) -> transom.SearchStep) {
        var step = transom.SearchStep.NoneFound
        editor.canvas.select { step = move($0) }
        took(step)
        if step != .NoneFound {
            editor.canvas.didMoveSelection(isFarAway: true)
        }
    }

    private func took(_ step: transom.SearchStep) {
        hasStartedOver = step == .StartedOver
        replaced = nil
        if step == .NoneFound {
            NSSound.beep()
        } else {
            origin = min(textView.primarySelection().anchor, textView.primarySelection().head)
        }
    }

    func selectAll() {
        whenFound { [weak self] in
            guard let self, textView.matchCount() > 0 else {
                NSSound.beep()
                return
            }
            editor.canvas.select { $0.selectMatches() }
            editor.window?.makeFirstResponder(editor.canvas)
            editor.refresh()
        }
    }

    // MARK: Replacing

    func replaceNext() {
        whenFound { [weak self] in
            guard let self, textView.searchProblem().empty() else {
                NSSound.beep()
                return
            }
            var step = transom.SearchStep.NoneFound
            editor.canvas.edit { step = $0.replaceMatch(std.string(last.replacement)) }
            took(step)
        }
    }

    func replaceAll() {
        whenFound { [weak self] in
            guard let self, textView.matchCount() > 0, editor.canvas.file.isReady else {
                NSSound.beep()
                return
            }
            var count: Int64 = 0
            editor.canvas.edit(isStayingPut: true) { count = $0.replaceMatches(std.string(last.replacement)) }
            replaced = count
            showCount()
        }
    }
}

extension EditorFinding {
    /// What's selected, when it's on one line and short enough to look for.
    var selectedText: String? {
        let span = textView.primarySelection()
        let document = editor.canvas.document
        guard span.anchor != span.head, abs(span.anchor.value - span.head.value) <= Self.longestTaken,
              document.lineOf(span.anchor) == document.lineOf(span.head) else {
            return nil
        }
        return document.string(in: document.nsRange(min(span.anchor, span.head), max(span.anchor, span.head)))
    }
}

/// Safe to send, since the main actor only stops a job between starting and finishing it, which any thread can.
private nonisolated final class Search: @unchecked Sendable {
    let job: transom.SearchJob

    init(job: transom.SearchJob) {
        self.job = job
    }

    @concurrent
    func run() async {
        job.run()
    }
}
#endif
