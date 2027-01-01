#if os(macOS)
import AppKit
import CxxStdlib
import os
import TransomCore
import TransomKit

/// What a Markdown file looks like. The file is read, and its text made, apart from the main thread, and then only
/// the parts that changed are laid out again.
final class MarkdownFilePreview: FilePreview {
    private static let logger = Logger(subsystem: "transom.app", category: "markdown")

    let markdown: MarkdownPane
    /// When it takes typing.
    let editing: MarkdownEditing?
    weak var tab: FileTab?
    let images: MarkdownImages
    let following: MarkdownFollowing
    var parts = MarkdownParts()
    private(set) var shown: MarkdownReading.Shown?
    // The text that's on screen, or is being read for it.
    private(set) var readText: transom.Rope?
    // The text that's on screen, with what was typed since it was read.
    private var shownText: transom.Rope?
    private var isReading = false
    private var needsNewLook = false
    // Where to go once there's something to go to.
    var waitingName: String?
    private var waitingTop: Int?

    init(of file: OpenFile, in tab: FileTab, editingWith editor: EditorView? = nil) {
        self.tab = tab
        let editingView = editor.map { _ in MarkdownEditingView() }
        markdown = MarkdownPane(editingView ?? MarkdownTextView())
        editing = editor.flatMap { editor in editingView.map { MarkdownEditing(in: $0, with: editor.canvas) } }
        images = MarkdownImages(in: tab.workspace) { [weak file] in file?.path ?? "" }
        following = MarkdownFollowing(in: markdown)
        super.init(of: file, showing: markdown)
        markdown.textView.onFocus = { [weak self] in self?.onFocus?() }
        markdown.finding.onFocus = { [weak self] in self?.onFocus?() }
        markdown.onZoom = { [weak self] in self?.onZoom?() }
        markdown.onScroll = { [weak self] in self?.following.previewScrolled() }
        markdown.onResize = { [weak self] in self?.following.refollow() }
        markdown.onAppearance = { [weak self] in self?.displayChanged() }
        markdown.textView.onTarget = { [weak self] target, place in self?.click(target, at: place) }
        markdown.textView.imageHost = { [weak images] in images?.host(of: $0) }
        markdown.textView.onClick = { [weak self] place in self?.goToCode(at: place) }
        images.onChange = { [weak self] in self?.changed($0) }
        images.isDark = isDark
        editing?.preview = self
        showBackground()
        update()
    }

    override var keyView: NSView {
        markdown.textView
    }

    override var zoomable: (any ZoomableView)? {
        markdown
    }

    override var finding: (any Finding)? {
        markdown.finding
    }

    override func arrange(beside editor: EditorView?) {
        super.arrange(beside: editor)
        following.follow(editor)
        following.refollow()
    }

    override func codeMoved() {
        editing?.showSelection()
        following.codeMoved()
    }

    override func cameBack() {
        images.refresh()
    }

    // MARK: Reading

    /// One reading goes on at a time, and what changes meanwhile is in the next.
    override func update() {
        // Half a file can mean something else.
        guard file.isReady, !isReading, editing?.isChanging != true else {
            return
        }
        let text = file.document.currentText()
        guard needsNewLook || readText.map({ !$0.isSameTree(text) }) ?? true else {
            return
        }
        readText = text
        editing?.canType = isShort(text)
        guard isShort(text) else {
            clear()
            say(String(localized: "This file is too large to preview."))
            if let tab, tab.isInFirstMode {
                // Not right now, since that takes this view away.
                Task { tab.showCode() }
            }
            return
        }
        say(nil)
        isReading = true
        let request = request(for: text)
        let started = ContinuousClock.now
        Task { [weak self] in
            let update = await MarkdownReading.read(request)
            guard let self else {
                return
            }
            isReading = false
            if editing != nil, !isStillWanted(update, of: text, isAllNew: request.isAllNew) {
                needsNewLook = needsNewLook || request.isAllNew
                if !isUpToDate {
                    readText = nil
                }
                self.update()
                return
            }
            show(update, of: text)
            let count = update.parts.count, milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
            Self.logger.debug("showed \(count, privacy: .public) parts in \(milliseconds, privacy: .public) ms")
            self.update()
        }
    }

    private func isShort(_ text: transom.Rope) -> Bool {
        text.byteCount() <= Int64(MarkdownReading.mostBytes)
    }

    private func request(for text: transom.Rope) -> MarkdownReading.Request {
        defer { needsNewLook = false }
        readEmptyPlace = emptyPlace
        return MarkdownReading.Request(
            text: DocumentText(text), look: look, toggled: parts.toggled, shown: shown, isAllNew: needsNewLook,
            cursor: editing?.cursor ?? 0, anchor: editing?.anchor
        )
    }

    /// Whether a reading that has just ended is of the text there is now, and of nothing that's on screen already. One
    /// in a new look is wanted for the same text too, as long as it takes the place of all there is.
    private func isStillWanted(_ update: MarkdownReading.Update, of text: transom.Rope, isAllNew: Bool) -> Bool {
        let isShown = shownText.map { $0.isSameTree(text) } == true && isUpToDate
        let isNew = isAllNew ? update.replaced == 0 ..< parts.parts.count : !isShown
        return isNew && file.document.currentText().isSameTree(text) && readEmptyPlace == emptyPlace
    }

    private var isUpToDate = false
    // The empty line that was read as if it had text, since the cursor was there.
    private var shownEmptyPlace: Int?
    private var readEmptyPlace: Int?

    private var emptyPlace: Int? {
        guard let cursor = editing?.cursor,
              transom.MarkdownPreview.isEmptyPlace(file.document.currentText(), .init(value: Int64(cursor))) else {
            return nil
        }
        return cursor
    }

    /// An empty line shows only while the cursor is there.
    func cursorMoved() {
        if isCurrent, emptyPlace != shownEmptyPlace {
            isUpToDate = false
            readText = nil
            update()
        }
    }

    /// Whether the cursor's line is on screen, if it's an empty one.
    var isEmptyPlaceShown: Bool {
        emptyPlace == shownEmptyPlace
    }

    var isCurrent: Bool {
        shownText.map { $0.isSameTree(file.document.currentText()) } == true
    }

    /// Reads the file here and now, for something that can't wait for another thread.
    func readNow() {
        let text = file.document.currentText()
        guard file.isReady, isShort(text), !(isCurrent && isUpToDate && isEmptyPlaceShown) else {
            return
        }
        readText = text
        show(MarkdownReading.readNow(request(for: text)), of: text)
    }

    /// Shows a change to plain text before the file is read again. False when it has to be read first.
    func take(_ change: Range<Int>, with added: String) -> Bool {
        guard let storage = markdown.textView.textStorage,
              let (part, place) = parts.take(change, with: added, in: storage.string as NSString) else {
            return false
        }
        // Whatever the next reading finds there, it isn't what's on screen.
        shown?.fingerprints[part] = 0
        isUpToDate = false
        storage.type(added, over: place)
        return true
    }

    /// The change is on screen, all of it.
    func tookChanges() {
        shownText = file.document.currentText()
        markdown.textView.settle()
    }

    var look: MarkdownLook {
        MarkdownLook(
            for: self, tabColumns: Int(file.document.indentation().tabColumns), isEditing: editing != nil
        )
    }

    /// Where in the file the text at the top is from.
    var topSource: Int? {
        markdown.topText.flatMap { parts.source(at: $0.place, in: markdown.textView.string as NSString) }
    }

    /// Scrolls to a place in the file, once there's something to scroll to.
    func start(at source: Int) {
        guard shown != nil else {
            waitingTop = source
            return
        }
        guard source > 0 else {
            return
        }
        layoutSubtreeIfNeeded()
        let place = parts.place(ofSource: source, in: markdown.textView.string as NSString)
        markdown.reveal(NSRange(location: place, length: 1), isAtTop: true)
    }

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    override func displayChanged() {
        needsNewLook = true
        images.isDark = isDark
        images.loadAllowed()
        showBackground()
        update()
    }

    private func showBackground() {
        let look = look
        markdown.textView.backgroundColor = look.background
        markdown.scrollView.backgroundColor = look.background
        markdown.textView.selectedTextAttributes = [.backgroundColor: look.selection]
        markdown.textView.insertionPointColor = look.cursor
        markdown.finding.color = look.match
        markdown.widestText = Settings.shared.display.preview.width.points
    }

    private func clear() {
        shown = nil
        shownText = nil
        replace(0 ..< parts.parts.count, with: [], sources: [])
    }

    private func show(_ update: MarkdownReading.Update, of text: transom.Rope) {
        shown = update.shown
        shownText = text
        shownEmptyPlace = readEmptyPlace
        isUpToDate = true
        let change = { self.replace(update.replaced, with: update.parts, sources: update.sources) }
        if let editing {
            editing.show(change)
        } else {
            change()
        }
        following.take(parts.blocksInOrder, of: text)
        if let name = waitingName.take() {
            go(to: name)
        }
        if let top = waitingTop.take() {
            start(at: top)
        }
    }

    func replace(_ range: Range<Int>, with new: [MarkdownPart], sources: [Int]) {
        guard let storage = markdown.textView.textStorage else {
            return
        }
        let before = markdown.top > 0 ? markdown.topText : nil
        let replaced = parts.replace(range, with: new, sources: sources)
        guard !new.isEmpty || replaced.length > 0 else {
            return
        }
        images.isBeingTyped = editing?.hasTyped == true
        let text = NSMutableAttributedString()
        new.forEach { text.append($0.text) }
        storage.exchange(replaced, for: text)
        // Only now, since what a click on one does is changed in the text on screen.
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let attachment = value as? MarkdownImageAttachment {
                images.add(attachment)
            }
        }
        markdown.textView.settle()
        if let before, before.place < replaced.location || before.place >= NSMaxRange(replaced) {
            let isBefore = before.place < replaced.location
            let place = before.place + (isBefore ? 0 : text.length - replaced.length)
            markdown.scroll(to: markdown.frame(of: NSRange(location: place, length: 1)).minY + before.offset)
        }
        markdown.finding.textChanged()
    }
}

// MARK: - Fences, and what images are written with

extension MarkdownFilePreview {
    /// Shows what the blocks of code and the images that the cursor is in are written with, and hides it around the
    /// others. Returns whether anything changed.
    func showWritten(at cursors: [Int]) -> Bool {
        // Otherwise, the next reading has it.
        guard isCurrent, isUpToDate, let shown else {
            return false
        }
        let changed = parts.parts.indices.filter { index in
            let written = parts.parts[index].written
            let places = cursors.map { $0 - parts.sources[index] }
            return !written.sources.isEmpty && written.around(places) != written.shown
        }
        guard !changed.isEmpty else {
            return false
        }
        let look = look
        for index in changed {
            let part = MarkdownBuilder.part(
                Int32(index), of: shown.preview, look: look, toggled: parts.toggled[index], cursors: cursors
            )
            replace(index ..< index + 1, with: [part], sources: parts.sources)
        }
        return true
    }
}
#endif
