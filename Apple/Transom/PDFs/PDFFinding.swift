#if os(macOS)
import AppKit
import PDFKit

/// Finding text in one PDF. PDFKit looks through it between other events, and says what it finds as it goes.
final class PDFFinding: NSObject, Finding, PDFDocumentDelegate {
    // Marking more slows down scrolling, and nobody goes through them all.
    private static let mostMatches = 2000

    private unowned let view: PDFTabView
    private(set) var bar: FindBar?
    private var matches: [PDFSelection] = []
    private var current: Int?
    private var isSearching = false
    private var hasStartedOver = false
    // What to do once there's an answer.
    private var waitingStep: Bool?
    private var searched: (text: String, matchesCase: Bool)?
    // The page that was in view when the text was first typed, which is where looking for it starts.
    private var origin = 0

    init(in view: PDFTabView) {
        self.view = view
    }

    private var last: LastSearch {
        .shared
    }

    private var document: PDFDocument? {
        view.pages.document
    }

    // MARK: The bar

    func open(replacing _: Bool) {
        if !useSelection() {
            last.takeShared()
        }
        origin = pageInView
        let bar = bar ?? makeBar()
        bar.show(last, isInSelection: false)
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        bar.focus(onReplacement: false)
        search()
    }

    private func makeBar() -> FindBar {
        let bar = FindBar(finding: self, options: [.matchCase])
        self.bar = bar
        view.addSubview(bar)
        return bar
    }

    func close() {
        guard let bar else {
            return
        }
        last.share()
        self.bar = nil
        bar.removeFromSuperview()
        stop()
        searched = nil
        matches = []
        view.pages.highlightedSelections = nil
        view.needsLayout = true
        view.window?.makeFirstResponder(view.pages)
    }

    var canUseSelection: Bool {
        view.pages.currentSelection?.string?.isEmpty == false
    }

    @discardableResult
    func useSelection() -> Bool {
        guard let text = view.pages.currentSelection?.string, !text.isEmpty, !text.contains(where: \.isNewline) else {
            return false
        }
        last.use(text)
        last.share()
        return true
    }

    func becomeActive() {
        view.onFocus?()
    }

    func setText(_ text: String) {
        last.text = text
        search()
    }

    func toggle(_ option: LastSearch.Option) {
        guard option == .matchCase else {
            NSSound.beep()
            return
        }
        last.options.formSymmetricDifference([option])
        bar?.show(last, isInSelection: false)
        search()
    }

    func isOn(_ option: LastSearch.Option) -> Bool {
        option == .matchCase && last.options.contains(option)
    }

    func replaceNext() {
        NSSound.beep()
    }

    // MARK: Searching

    private var pageInView: Int {
        guard let document, let page = view.pages.currentPage else {
            return 0
        }
        return max(document.index(for: page), 0)
    }

    private func stop() {
        document?.cancelFindString()
        isSearching = false
        waitingStep = nil
    }

    private func search() {
        stop()
        matches = []
        current = nil
        hasStartedOver = false
        view.pages.highlightedSelections = nil
        searched = (last.text, last.options.contains(.matchCase))
        guard let document, !last.text.isEmpty else {
            showCount()
            return
        }
        isSearching = true
        document.delegate = self
        showCount()
        document.beginFindString(
            last.text, withOptions: last.options.contains(.matchCase) ? [] : .caseInsensitive
        )
    }

    func didMatchString(_ match: PDFSelection) {
        // PDFKit goes on using the one it hands over.
        if let match = match.copy() as? PDFSelection {
            take(match)
        }
    }

    func documentDidEndDocumentFind(_: Notification) {
        finish()
    }

    private func take(_ match: PDFSelection) {
        guard isSearching, matches.count < Self.mostMatches else {
            return
        }
        matches.append(match)
        if current == nil, let page = match.pages.first, let document, document.index(for: page) >= origin {
            show(matches.count - 1)
        }
        if matches.count == Self.mostMatches {
            document?.cancelFindString()
            finish()
        }
    }

    private func finish() {
        guard isSearching else {
            return
        }
        isSearching = false
        view.pages.highlightedSelections = matches.map { match in
            match.color = .systemYellow.withAlphaComponent(0.5)
            return match
        }
        if current == nil, !matches.isEmpty {
            show(0)
        }
        if let isBackward = waitingStep {
            waitingStep = nil
            goToNext(isBackward: isBackward)
        }
        showCount()
    }

    func goToNext(isBackward: Bool) {
        if last.text.isEmpty {
            last.takeShared()
        }
        guard !last.text.isEmpty else {
            NSSound.beep()
            return
        }
        last.share()
        if searched?.text != last.text || searched?.matchesCase != last.options.contains(.matchCase) {
            // The first one found is the next one then.
            origin = pageInView
            search()
            return
        }
        guard !isSearching else {
            waitingStep = isBackward
            return
        }
        guard !matches.isEmpty else {
            NSSound.beep()
            return
        }
        let next = (current ?? (isBackward ? matches.count : -1)) + (isBackward ? -1 : 1)
        hasStartedOver = !matches.indices.contains(next)
        show((next + matches.count) % matches.count)
    }

    private func show(_ index: Int) {
        current = index
        let match = matches[index]
        origin = match.pages.first.flatMap { document?.index(for: $0) } ?? origin
        view.pages.setCurrentSelection(match, animate: false)
        view.pages.scrollSelectionToVisible(nil)
        showCount()
    }

    private func showCount() {
        guard let bar else {
            return
        }
        guard !last.text.isEmpty, !matches.isEmpty || !isSearching else {
            bar.showResult("")
            return
        }
        guard !matches.isEmpty else {
            bar.showResult(String(localized: "Not found"), isProblem: true)
            return
        }
        let all = matches.count.formatted() + (isSearching || matches.count == Self.mostMatches ? "+" : "")
        let place = current.map { String(localized: "\(($0 + 1).formatted()) of \(all)") }
            ?? String(localized: "\(all) found")
        bar.showResult(hasStartedOver ? String(localized: "\(place), started over") : place)
    }
}
#endif
