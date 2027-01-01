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
    /// Finds in the file's own text, when it takes typing.
    private(set) var editingFinding: EditorFinding?
    private var findingPlace: MarkdownFindingPlace?

    /// What's found may have changed, or where it is on screen.
    func findAgain() {
        editingFinding?.startIfNeeded()
        findingPlace?.mark()
    }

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
        if let editor, let editing {
            editor.finding.close()
            let place = MarkdownFindingPlace(editing, in: markdown)
            editingFinding = EditorFinding(in: place)
            findingPlace = place
        }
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
        editingFinding ?? markdown.finding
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
            cursor: editing?.cursor ?? 0, ends: editing?.ends ?? [], isBlockAsCode: isBlockAsCode
        )
    }

    /// Whether a reading that has just ended is of the text there is now, and of nothing that's on screen already. One
    /// in a new look is wanted for the same text too, as long as it takes the place of all there is.
    private func isStillWanted(_ update: MarkdownReading.Update, of text: transom.Rope, isAllNew: Bool) -> Bool {
        let isShown = shownText.map { $0.isSameTree(text) } == true && isUpToDate
        let isNew = isAllNew ? update.replaced == 0 ..< parts.parts.count : !isShown
        return isNew && file.document.currentText().isSameTree(text) && readEmptyPlace == emptyPlace
    }

    private(set) var isUpToDate = false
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

    /// Whether the block with the cursor is shown as its code, until the cursor leaves it.
    private(set) var isBlockAsCode = false

    /// An empty line shows only while the cursor is there.
    func cursorMoved() {
        leaveBlock()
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
        (markdown.textView as? MarkdownEditingView)?.others.show(in: look)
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
        findAgain()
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
        if editing?.hasTyped == true {
            markdown.textView.settleSoon()
        } else {
            markdown.textView.settle()
        }
        if let before, before.place < replaced.location || before.place >= NSMaxRange(replaced) {
            let isBefore = before.place < replaced.location
            let place = before.place + (isBefore ? 0 : text.length - replaced.length)
            markdown.scroll(to: markdown.frame(of: NSRange(location: place, length: 1)).minY + before.offset)
        }
        markdown.finding.textChanged()
    }
}

extension MarkdownFilePreview {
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
        markdown.textView.settleSoon()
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

    // MARK: A block as its code

    /// Shows it that way, or as it looks again. False when it shows all of its code already.
    func toggleBlockAsCode() -> Bool {
        isBlockAsCode.toggle()
        readAgain()
        if isBlockAsCode, !parts.parts.contains(where: { $0.written.chosen != nil }) {
            isBlockAsCode = false
            return false
        }
        return true
    }

    private func readAgain() {
        isUpToDate = false
        readText = nil
        readNow()
        editing?.showSelection()
    }

    private func leaveBlock() {
        guard isBlockAsCode, isCurrent, isUpToDate, let cursor = editing?.cursor else {
            return
        }
        let isInside = parts.parts.indices.contains { index in
            let inside = cursor - parts.sources[index]
            return parts.parts[index].written.chosen.map { $0.lowerBound <= inside && inside <= $0.upperBound } == true
        }
        if !isInside {
            isBlockAsCode = false
            isUpToDate = false
            readText = nil
            update()
        }
    }
}
#endif
