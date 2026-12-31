#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// Finding in all of a project's files, below its editors. It stays open while someone works through what it found.
final class SearchPanel: NSView {
    let search: ProjectSearch
    weak var controller: EditorWindowController?
    /// Whether the preview was used after any of the window's other editors.
    private(set) var isPreviewUsed = false

    // Whether nobody asked for ignored files but the last folder from the tree, so the next one can do without.
    private var includesIgnoredForFolder = false
    private let fields = SearchFields()
    private let table = SearchTable()
    private let preview: SearchPreview
    private let split = EditorSplit(isSideBySide: true)
    private var showing: Task<Void, Never>?

    init(in project: OpenProject) {
        search = ProjectSearch(in: project)
        preview = SearchPreview(workspace: project)
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        preview.panel = self
        split.setViews([table, preview], shares: [0.45, 0.55])
        addSubview(fields)
        addSubview(split)
        connect()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Find in Files"))
        update()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private func connect() {
        search.onChange = { [weak self] in self?.update() }
        search.onTextChange = { [weak self] in self?.table.refresh($0) }
        fields.onType = { [weak self] in self?.typed() }
        fields.onReturn = { [weak self] in self?.returnPressed(isBackward: $0) }
        fields.onDown = { [weak self] in self?.table.focus() }
        fields.onClose = { [weak self] in self?.controller?.closeSearch(nil) }
        fields.onButton = { [weak self] in self?.takeKeyboard() }
        table.onSelect = { [weak self] in self?.showSoon($0) }
        table.onOpen = { [weak self] in self?.open($0) }
        table.onEscape = { [weak self] in self?.controller?.closeSearch(nil) }
        table.onChoose = { [weak self] in self?.showCounts() }
    }

    override var isFlipped: Bool {
        true
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        layOutParts()
    }

    private func layOutParts() {
        let height = fields.height
        fields.frame = NSRect(x: 0, y: 0, width: bounds.width, height: height)
        split.frame = NSRect(x: 0, y: height, width: bounds.width, height: max(bounds.height - height, 0))
        split.adjustSubviews()
    }

    // MARK: The keyboard

    /// Whether it's in the panel, the preview included.
    var hasKeyboard: Bool {
        (window?.firstResponder as? NSView)?.isDescendant(of: self) == true
    }

    /// Whether it's in the fields or the list.
    var isSearching: Bool {
        hasKeyboard && (window?.firstResponder as? NSView)?.isDescendant(of: preview) == false
    }

    private func takeKeyboard() {
        if !isSearching {
            fields.focus(onReplacement: false)
        }
    }

    // MARK: The preview

    var part: EditorPart {
        preview
    }

    var previewed: FileTab? {
        preview.front
    }

    func previewUsed() {
        isPreviewUsed = true
        controller?.showStatus()
    }

    func editorsUsed() {
        isPreviewUsed = false
    }

    func openInEditors(_ path: String) {
        controller?.area.open(path)
    }

    // MARK: Opening and closing

    /// Ignored files are included when a folder that's ignored was asked for, since nothing would be found otherwise.
    func look(in folders: [String], includingIgnored: Bool) {
        search.settings.look(in: folders)
        if includingIgnored {
            let isNew = search.settings.options.insert(.ignored).inserted
            includesIgnoredForFolder = includesIgnoredForFolder || isNew
        } else if includesIgnoredForFolder {
            includesIgnoredForFolder = false
            search.settings.options.remove(.ignored)
        }
    }

    /// Shows what was looked for before, or `text` when there's some.
    func open(replacing isReplacing: Bool, lookingFor text: String?) {
        if let text {
            search.settings.look(for: text)
        }
        search.settings.isReplacing = isReplacing
        fields.show(search.settings)
        layOutParts()
        fields.focus(onReplacement: isReplacing && !search.settings.text.isEmpty)
        if search.isCurrent {
            update()
        } else {
            search.search()
        }
    }

    func close() {
        search.stop()
        showing?.cancel()
        isPreviewUsed = false
        preview.empty()
    }

    // MARK: Searching

    private func typed() {
        fields.fill(&search.settings)
        search.typed()
        showCounts()
    }

    func isOn(_ option: LastSearch.Option) -> Bool {
        search.settings.options.contains(option)
    }

    func toggle(_ option: LastSearch.Option) {
        search.settings.options.formSymmetricDifference([option])
        if option == .ignored {
            includesIgnoredForFolder = false
        }
        fields.show(search.settings)
        search.search()
    }

    private func returnPressed(isBackward: Bool) {
        if search.isCurrent {
            goToNeighbor(isBackward ? -1 : 1)
        } else {
            search.search()
        }
    }

    // MARK: What was found

    private func update() {
        table.show(search.results, isReplacing: search.settings.isReplacing)
        showCounts()
        switch search.outcome {
        case .found, .replaced: showFirst()
        case .none, .badPattern, .failed: preview.empty()
        case .searching: break
        }
    }

    /// Once a search is over, the preview shows something from it.
    private func showFirst() {
        if let selected = table.selected {
            // Closing the panel empties the preview, and leaves the list as it was.
            if previewed == nil {
                showSoon(selected)
            }
            return
        }
        if let first = search.results.neighbor(of: nil, 1) {
            table.select(first)
        } else {
            preview.empty()
        }
    }

    private func showCounts() {
        let results = search.results
        var isProblem = false
        let text: String
        switch search.outcome {
        case .none: text = ""
        case .searching: text = String(localized: "Searching…")
        case .found where results.files.isEmpty: text = String(localized: "Nothing found")
        case let .found(isLimited):
            let count = results.matchCount.formatted()
            let files = results.files.count.formatted()
            text = isLimited
                ? String(localized: "The first \(count), in \(files) files. There are more.")
                : results.files.count == 1
                ? String(localized: "\(count) in 1 file") : String(localized: "\(count) in \(files) files")
        case let .replaced(matches, files):
            text = files == 1 ? String(localized: "\(matches.formatted()) replaced in 1 file")
                : String(localized: "\(matches.formatted()) replaced in \(files.formatted()) files")
        case .badPattern:
            isProblem = true
            text = String(localized: "Not a valid pattern")
        case let .failed(failure):
            isProblem = true
            text = failure
        }
        fields.showResult(text, isProblem: isProblem)
        let chosen = results.chosen
        let title = !search.canReplace ? String(localized: "Replace")
            : chosen.files == 1 ? String(localized: "Replace \(chosen.matches.formatted()) in 1 File")
            : String(localized: "Replace \(chosen.matches.formatted()) in \(chosen.files.formatted()) Files")
        fields.showReplacing(title, isPossible: search.canReplace)
    }

    // MARK: Going through it

    var hasResults: Bool {
        !search.results.files.isEmpty
    }

    /// Goes to the next match, or the one before: in the preview when the keyboard is in the panel, and otherwise in
    /// the editors.
    func goToNeighbor(_ step: Int) {
        let isHere = hasKeyboard
        guard let row = search.results.neighbor(of: table.selected, step) else {
            NSSound.beep()
            return
        }
        table.show(search.results, isReplacing: search.settings.isReplacing)
        table.select(row)
        if !isHere {
            open(row)
        }
    }

    private func open(_ row: SearchResults.Row) {
        guard let match = row.match, let controller else {
            return
        }
        controller.area.open(row.file.path).show(match, in: row.file, of: search)
    }

    /// Once the arrows pause, since each file has to be opened first.
    private func showSoon(_ row: SearchResults.Row?) {
        showing?.cancel()
        let match: SearchMatch
        switch row {
        case let .file(file):
            guard let first = file.matches.first else {
                return
            }
            match = first
        case let .match(found, _): match = found
        case nil: return
        }
        guard let file = row?.file else {
            return
        }
        let isShown = previewed?.path == file.path
        showing = Task { [weak self] in
            if !isShown {
                try? await Task.sleep(for: .milliseconds(60))
            }
            if !Task.isCancelled, let self, window != nil {
                preview.tab(for: file.path).show(match, in: file, of: search)
            }
        }
    }
}

private extension FileTab {
    func show(_ match: SearchMatch, in file: SearchedFile, of search: ProjectSearch) {
        go(near: match.now.line) { canvas in
            let place = search.place(of: match, in: file, canvas.file)
            let range = transom.ByteRange(start: place.start, end: place.end)
            canvas.select { $0.setSelection(range.start, range.end) }
        }
    }
}
#endif
