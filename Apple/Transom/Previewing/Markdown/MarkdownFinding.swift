#if os(macOS)
import AppKit

/// Finding text in one Markdown preview.
final class MarkdownFinding: Finding {
    // Marking more slows down scrolling, and nobody goes through them all.
    private static let mostMatches = 5000

    private unowned let pane: MarkdownPane
    private(set) var bar: FindBar?
    /// Behind what's found.
    var color = NSColor.findHighlightColor
    var onFocus: (() -> Void)?
    private var matches: [NSRange] = []
    private var current: Int?
    private var hasStartedOver = false
    // Where the text was when it was first typed, which is where looking for it starts.
    private var origin = 0

    init(in pane: MarkdownPane) {
        self.pane = pane
    }

    private var last: LastSearch {
        .shared
    }

    private var textView: MarkdownTextView {
        pane.textView
    }

    // MARK: The bar

    func open(replacing _: Bool) {
        if !useSelection() {
            last.takeShared()
        }
        origin = textView.selectedRange().length > 0 ? textView.selectedRange().location : pane.topText?.place ?? 0
        let bar = bar ?? makeBar()
        bar.show(last, isInSelection: false)
        pane.needsLayout = true
        pane.layoutSubtreeIfNeeded()
        bar.focus(onReplacement: false)
        search()
        goToFirst()
    }

    private func makeBar() -> FindBar {
        let bar = FindBar(finding: self, options: [.matchCase])
        self.bar = bar
        pane.addSubview(bar)
        return bar
    }

    func close() {
        guard let bar else {
            return
        }
        last.share()
        self.bar = nil
        bar.removeFromSuperview()
        matches = []
        mark()
        pane.needsLayout = true
        pane.window?.makeFirstResponder(textView)
    }

    private var selectedText: String? {
        let range = textView.selectedRange()
        guard range.length > 0 else {
            return nil
        }
        let text = (textView.string as NSString).substring(with: range)
        return text.contains(where: \.isNewline) ? nil : text
    }

    var canUseSelection: Bool {
        selectedText != nil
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
        onFocus?()
    }

    func setText(_ text: String) {
        last.text = text
        search()
        goToFirst()
    }

    func toggle(_ option: LastSearch.Option) {
        guard option == .matchCase else {
            NSSound.beep()
            return
        }
        last.options.formSymmetricDifference([option])
        bar?.show(last, isInSelection: false)
        search()
        goToFirst()
    }

    func isOn(_ option: LastSearch.Option) -> Bool {
        option == .matchCase && last.options.contains(option)
    }

    func replaceNext() {
        NSSound.beep()
    }

    // MARK: Searching

    /// Looks again in text that changed, and stays where it was.
    func textChanged() {
        if bar != nil {
            search()
        }
    }

    private func search() {
        matches = []
        current = nil
        hasStartedOver = false
        let text = textView.string as NSString
        let options: NSString.CompareOptions = last.options.contains(.matchCase) ? [] : .caseInsensitive
        var from = 0
        while !last.text.isEmpty, matches.count < Self.mostMatches {
            let rest = NSRange(location: from, length: text.length - from)
            let found = text.range(of: last.text, options: options, range: rest)
            guard found.length > 0 else {
                break
            }
            matches.append(found)
            from = NSMaxRange(found)
        }
        mark()
        showCount()
    }

    private func mark() {
        guard let manager = textView.layoutManager else {
            return
        }
        let all = NSRange(location: 0, length: textView.textStorage?.length ?? 0)
        manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
        for match in matches {
            manager.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: match)
        }
    }

    private func goToFirst() {
        guard !matches.isEmpty else {
            return
        }
        show(matches.firstIndex { $0.location >= origin } ?? 0)
        hasStartedOver = false
    }

    func goToNext(isBackward: Bool) {
        if last.text.isEmpty {
            last.takeShared()
        }
        last.share()
        if bar == nil {
            search()
        }
        guard !matches.isEmpty else {
            NSSound.beep()
            return
        }
        let place = textView.selectedRange()
        let next = isBackward ? matches.lastIndex { NSMaxRange($0) <= place.location }
            : matches.firstIndex { $0.location >= NSMaxRange(place) }
        hasStartedOver = next == nil
        show(next ?? (isBackward ? matches.count - 1 : 0))
        if bar == nil {
            matches = []
            mark()
        }
    }

    private func show(_ index: Int) {
        current = index
        textView.setSelectedRange(matches[index])
        pane.reveal(matches[index])
        textView.showFindIndicator(for: matches[index])
        showCount()
    }

    private func showCount() {
        guard let bar else {
            return
        }
        guard !last.text.isEmpty else {
            bar.showResult("")
            return
        }
        guard !matches.isEmpty else {
            bar.showResult(String(localized: "Not found"), isProblem: true)
            return
        }
        let all = matches.count.formatted() + (matches.count == Self.mostMatches ? "+" : "")
        let place = current.map { String(localized: "\(($0 + 1).formatted()) of \(all)") }
            ?? String(localized: "\(all) found")
        bar.showResult(hasStartedOver ? String(localized: "\(place), started over") : place)
    }
}
#endif
