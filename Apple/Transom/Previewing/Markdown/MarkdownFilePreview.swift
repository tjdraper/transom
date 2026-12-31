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

    private let markdown = MarkdownPane()
    private weak var tab: FileTab?
    private let images: MarkdownImages
    private let following: MarkdownFollowing
    private var parts = MarkdownParts()
    private var shown: MarkdownReading.Shown?
    // The text that's on screen, or is being read for it.
    private var readText: transom.Rope?
    private var isReading = false
    private var needsNewLook = false
    // Where to go once there's something to go to.
    private var waitingName: String?

    init(of file: OpenFile, in tab: FileTab) {
        self.tab = tab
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
        following.codeMoved()
    }

    override func cameBack() {
        images.refresh()
    }

    // MARK: Reading

    /// One reading goes on at a time, and what changes meanwhile is in the next.
    override func update() {
        // Half a file can mean something else.
        guard file.isReady, !isReading else {
            return
        }
        let text = file.document.currentText()
        guard needsNewLook || readText.map({ !$0.isSameTree(text) }) ?? true else {
            return
        }
        readText = text
        guard text.byteCount() <= Int64(MarkdownReading.mostBytes) else {
            clear()
            say(String(localized: "This file is too large to preview."))
            return
        }
        say(nil)
        isReading = true
        let request = MarkdownReading.Request(
            text: DocumentText(text), look: look, toggled: parts.toggled, shown: shown, isAllNew: needsNewLook
        )
        needsNewLook = false
        let started = ContinuousClock.now
        Task { [weak self] in
            let update = await MarkdownReading.read(request)
            guard let self else {
                return
            }
            isReading = false
            show(update, of: text)
            let count = update.parts.count, milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
            Self.logger.debug("showed \(count, privacy: .public) parts in \(milliseconds, privacy: .public) ms")
            self.update()
        }
    }

    private var look: MarkdownLook {
        MarkdownLook(for: self, tabColumns: Int(file.document.indentation().tabColumns))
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
        markdown.finding.color = look.match
        markdown.widestText = Settings.shared.display.preview.width.points
    }

    private func clear() {
        shown = nil
        replace(0 ..< parts.parts.count, with: [], sources: [])
    }

    private func show(_ update: MarkdownReading.Update, of text: transom.Rope) {
        shown = update.shown
        replace(update.replaced, with: update.parts, sources: update.sources)
        following.take(parts.blocksInOrder, of: text)
        if let name = waitingName.take() {
            go(to: name)
        }
    }

    private func replace(_ range: Range<Int>, with new: [MarkdownPart], sources: [Int]) {
        guard let storage = markdown.textView.textStorage else {
            return
        }
        let before = markdown.top > 0 ? markdown.topText : nil
        let replaced = parts.replace(range, with: new, sources: sources)
        guard !new.isEmpty || replaced.length > 0 else {
            return
        }
        let text = NSMutableAttributedString()
        new.forEach { text.append($0.text) }
        storage.replaceCharacters(in: replaced, with: text)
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

    // MARK: Images

    private func changed(_ attachment: MarkdownImageAttachment) {
        if markdown.textView.show(attachment, loading: images.unloadedAddress(of: attachment)) {
            following.refollow()
        }
    }

    var imageHosts: [String] {
        images.hosts
    }

    // MARK: Clicks

    private func goToCode(at place: Int) {
        if let source = parts.source(at: place, in: markdown.textView.string as NSString) {
            following.goToCode(at: source)
        }
    }

    private func click(_ target: MarkdownTarget, at place: Int) {
        switch target.kind {
        case let .loadImage(address): images.load(address)
        case let .details(index): toggle(index, at: place)
        case let .address(address): open(address)
        }
    }

    private func toggle(_ details: Int, at place: Int) {
        guard let index = parts.part(at: place), let shown else {
            return
        }
        parts.toggle(details, inPart: index)
        let part = MarkdownBuilder.part(Int32(index), of: shown.preview, look: look, toggled: parts.toggled[index])
        replace(index ..< index + 1, with: [part], sources: parts.sources)
        if let readText {
            following.take(parts.blocksInOrder, of: readText)
        }
    }

    private func open(_ address: String) {
        guard let tab else {
            return
        }
        switch MarkdownLink(address, inFile: file.path, root: tab.workspace.openProject?.project.path) {
        case let .here(name):
            go(to: name)
        case let .file(path, name):
            tab.part?.becomeActive()
            tab.part?.area?.open(path, showing: name)
        case let .elsewhere(url):
            NSWorkspace.shared.open(url)
        case .refused:
            FailureAlert.show(
                String(localized: "This link can’t be opened from here"),
                String(localized: """
                It isn’t to a web page, an email address, or a file in this project: \(address)
                """),
                over: window
            )
        }
    }

    /// Goes to a heading, or to something else that has a name.
    func go(to name: String) {
        guard let shown else {
            waitingName = name
            return
        }
        guard !name.isEmpty else {
            markdown.scroll(to: 0)
            following.previewScrolled()
            return
        }
        let block = shown.preview.blockNamed(std.string(name))
        let index = (0 ..< shown.preview.partCount()).last { shown.preview.part($0).block <= block }
        guard block >= 0, let index,
              let place = parts.place(ofBlock: Int(block - shown.preview.part(index).block), inPart: Int(index)) else {
            NSSound.beep()
            return
        }
        markdown.reveal(place, isAtTop: true)
        following.previewScrolled()
    }
}
#endif
