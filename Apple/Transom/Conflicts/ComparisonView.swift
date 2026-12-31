#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// Both versions of a file with conflicts, side by side, in place of its editor. It has the keyboard: up and down
/// go between the changes, and left and right choose a side.
final class ComparisonView: NSView {
    private static let titleHeight: CGFloat = 24

    let file: OpenFile
    private(set) var versions: ComparedVersions?
    private(set) var current = 0
    /// Called when what's chosen changes, or which change is the current one.
    var onChange: (() -> Void)?
    /// Called when there's nothing left to settle.
    var onSettled: (() -> Void)?
    var onFocus: (() -> Void)?
    var onFailure: ((any Error) -> Void)?

    private var shown: ComparisonLayout?
    private var around: [Int: Int64] = [:]
    private var parsing: [BackgroundParsing] = []
    private var asking: Task<Void, Never>?
    private let table = ComparisonTable()
    private let scrollView = NSScrollView()
    private let mineTitle = ComparisonView.title()
    private let theirsTitle = ComparisonView.title()

    init(of file: OpenFile) {
        self.file = file
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        let column = NSTableColumn(identifier: .init("lines"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.onPress = { [weak self] row in self?.pressed(row) }
        table.setAccessibilityLabel(String(localized: "Changes"))
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        for view in [mineTitle, theirsTitle, scrollView] {
            addSubview(view)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Both versions"))
        update()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private static func title() -> NSTextField {
        let title = NSTextField(labelWithString: "")
        title.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingTail
        return title
    }

    // MARK: What it compares

    /// Compares the file as it is now, once everything typed in it has been answered.
    func update() {
        guard let link = file.link else {
            return
        }
        asking?.cancel()
        asking = Task { [weak self, client = file.runner.client] in
            do {
                let found = try await client.conflicts(of: link)
                if !Task.isCancelled {
                    self?.show(found)
                }
            } catch {
                // Without a connection it goes on showing what it has, and the next one brings another update.
                if !Task.isCancelled, self?.versions == nil {
                    self?.onFailure?(error)
                }
            }
        }
    }

    private func show(_ found: ConflictedText) {
        guard let settling = found.conflicts else {
            onSettled?()
            return
        }
        guard settling.isComplete, versions?.settling != settling || versions?.text != found.text else {
            return
        }
        let new = ComparedVersions(found.text, settling, language: file.document.language())
        let isFirst = versions == nil
        if let versions, versions.settling.from == settling.from {
            new.takeChoices(from: versions)
        } else {
            current = 0
            around = [:]
        }
        versions = new
        current = min(current, max(new.changes.count - 1, 0))
        parsing = [BackgroundParsing(of: new.mine), BackgroundParsing(of: new.theirs)]
        let names = ConflictNames(settling)
        mineTitle.stringValue = names.mine
        theirsTitle.stringValue = names.theirs
        reload()
        if isFirst {
            reveal()
        }
        onChange?()
    }

    // MARK: Choosing

    var currentChoice: transom.ConflictChoice? {
        versions.flatMap { $0.choices.indices.contains(current) ? $0.choices[current] : nil }
    }

    var canKeepBoth: Bool {
        versions.map { $0.changes.indices.contains(current) && $0.changes[current].canKeepBoth() } ?? false
    }

    /// Chooses for the current change, and goes on to the next one that has no choice yet.
    func choose(_ choice: transom.ConflictChoice) {
        guard let versions, versions.changes.indices.contains(current) else {
            NSSound.beep()
            return
        }
        versions.choose(choice, for: current)
        let order = versions.choices.indices.map { (current + $0) % versions.choices.count }
        let next = order.first { versions.choices[$0] == .Undecided } ?? current
        go(to: next)
        onChange?()
    }

    private func go(to index: Int) {
        current = index
        redraw()
        reveal()
        if let versions {
            NSAccessibility.post(
                element: self, notification: .announcementRequested,
                userInfo: [.announcement: title(of: index, in: versions)]
            )
        }
    }

    @objc func goToNextChange(_: Any?) { step(1) }
    @objc func goToPreviousChange(_: Any?) { step(-1) }

    /// Starts over at the end.
    private func step(_ step: Int) {
        guard let count = versions?.changes.count, count > 0 else {
            NSSound.beep()
            return
        }
        go(to: (current + step + count) % count)
    }

    private func pressed(_ row: Int) {
        window?.makeFirstResponder(self)
        guard let shown, shown.rows.indices.contains(row) else {
            return
        }
        switch shown.rows[row] {
        case let .change(index), let .more(_, index), let .lines(_, _, index?):
            if index != current {
                current = index
                redraw()
            }
        case .lines, .hidden: break
        }
    }

    // MARK: The keyboard

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        onFocus?()
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else {
            super.keyDown(with: event)
            return
        }
        switch event.specialKey {
        case .downArrow: step(1)
        case .upArrow: step(-1)
        case .leftArrow: choose(.Mine)
        case .rightArrow: choose(.Theirs)
        case .pageDown: scrollView.pageDown(nil)
        case .pageUp: scrollView.pageUp(nil)
        case .home: table.scrollRowToVisible(0)
        case .end: table.scrollRowToVisible(table.numberOfRows - 1)
        default: super.keyDown(with: event)
        }
    }

    // MARK: Layout

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    private var theme: EditorTheme {
        .current(for: self)
    }

    override func updateLayer() {
        layer?.backgroundColor = theme.background
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        reload()
    }

    override func layout() {
        super.layout()
        let half = (bounds.width / 2).rounded(.down)
        mineTitle.frame = NSRect(x: 12, y: 5, width: max(half - 24, 0), height: 16)
        theirsTitle.frame = NSRect(x: half + 12, y: 5, width: max(half - 24, 0), height: 16)
        scrollView.frame = NSRect(
            x: 0, y: Self.titleHeight, width: bounds.width, height: max(bounds.height - Self.titleHeight, 0)
        )
        table.sizeLastColumnToFit()
        if shown?.style.width != rowWidth {
            reload()
        }
    }

    private var rowWidth: CGFloat {
        scrollView.contentView.bounds.width
    }

    private func reload() {
        guard let versions, rowWidth > 0 else {
            return
        }
        shown = ComparisonLayout(
            versions, around: around,
            font: .current(tabColumns: Int(file.document.indentation().tabColumns)),
            theme: theme, width: rowWidth
        )
        needsDisplay = true
        table.reloadData()
    }

    /// Shows the text in the font and colors the settings have now.
    func displayChanged() {
        reload()
    }

    private func redraw() {
        if let range = Range(table.rows(in: table.visibleRect)), !range.isEmpty {
            table.reloadData(forRowIndexes: IndexSet(range), columnIndexes: [0])
        }
    }

    /// Scrolls to the current change, with a little of what's before it.
    private func reveal() {
        layoutSubtreeIfNeeded()
        guard let rows = shown?.rows(ofChange: current) else {
            return
        }
        let change = table.rect(ofRow: rows.lowerBound).union(table.rect(ofRow: rows.upperBound))
        let visible = scrollView.contentView.bounds
        guard !visible.contains(change) else {
            return
        }
        let margin = visible.height / 5
        let most = max(table.frame.height - visible.height, 0)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(max(change.minY - margin, 0), most)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func title(of index: Int, in versions: ComparedVersions) -> String {
        String(localized: "Change \(index + 1) of \(versions.changes.count)")
    }
}

extension ComparisonView: NSMenuItemValidation {
    func validateMenuItem(_: NSMenuItem) -> Bool {
        versions != nil
    }
}

extension ComparisonView: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in _: NSTableView) -> Int {
        shown?.rows.count ?? 0
    }

    func tableView(_: NSTableView, heightOfRow row: Int) -> CGFloat {
        shown?.heights[row] ?? 1
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard let versions, let shown else {
            return nil
        }
        for job in parsing {
            job.startIfNeeded { [weak self] in self?.redraw() }
        }
        switch shown.rows[row] {
        case let .change(index):
            let names = ConflictNames(versions.settling)
            return ComparedChangeView(
                title(of: index, in: versions), names: (names.mine, names.theirs), choice: versions.choices[index],
                canKeepBoth: versions.changes[index].canKeepBoth(), isCurrent: index == current
            ) { [weak self] command in
                self?.choose(with: command, for: index)
            }
        case let .lines(mine, theirs, change):
            return shown.view(ofMine: mine, theirs: theirs, change: change, isCurrent: change == current)
        case let .hidden(count, gap):
            return HiddenLinesView(String(localized: "\(count) lines are the same")) { [weak self] in
                self?.around[gap, default: ComparisonRows.shownAround] += ComparisonRows.shownMore
                self?.reload()
            }
        case let .more(count, _):
            return HiddenLinesView(String(localized: "This change has \(count) more lines"), onShow: nil)
        }
    }

    /// Runs the command, which is about the current change, so this one is made that first.
    private func choose(with command: Command, for index: Int) {
        current = index
        window?.makeFirstResponder(self)
        NSApp.sendAction(command.action, to: nil, from: command.menuItem())
    }
}

/// Leaves the keyboard to the comparison.
private final class ComparisonTable: NSTableView {
    var onPress: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        onPress?(row(at: convert(event.locationInWindow, from: nil)))
    }
}
#endif
