#if os(macOS)
import AppKit

/// The list of what a search found, by file.
final class SearchTable: NSScrollView {
    private static let rowHeight: CGFloat = 22

    /// Called when another row is selected.
    var onSelect: ((SearchResults.Row?) -> Void)?
    /// Called to open a match in the editors.
    var onOpen: ((SearchResults.Row) -> Void)?
    var onEscape: (() -> Void)?
    /// Called when what's to be replaced changes.
    var onChoose: (() -> Void)?

    fileprivate let table = SearchTableView()
    private var results: SearchResults?
    private var isReplacing = false
    // Whether the selection only moves with its row.
    private var isReloading = false

    init() {
        super.init(frame: .zero)
        table.addTableColumn(NSTableColumn(identifier: .init("result")))
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.style = .fullWidth
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.owner = self
        table.setAccessibilityLabel(String(localized: "Search results"))
        documentView = table
        hasVerticalScroller = true
        drawsBackground = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    var selected: SearchResults.Row? {
        row(at: table.selectedRow)
    }

    private func row(at index: Int) -> SearchResults.Row? {
        guard let rows = results?.rows, rows.indices.contains(index) else {
            return nil
        }
        return rows[index]
    }

    // MARK: What it shows

    /// Shows results, with the same row selected when it's still there.
    func show(_ results: SearchResults, isReplacing: Bool) {
        let before = selected
        self.results = results
        self.isReplacing = isReplacing
        isReloading = true
        table.reloadData()
        if let before, let index = results.rows.firstIndex(where: { $0.id == before.id })
            ?? results.row(like: before).flatMap({ row in results.rows.firstIndex { $0.id == row.id } }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
        } else {
            // It would otherwise keep the number of the row, which is another one now.
            table.deselectAll(nil)
        }
        isReloading = false
    }

    func select(_ row: SearchResults.Row) {
        guard let results, let index = results.rows.firstIndex(where: { $0.id == row.id }) else {
            return
        }
        if table.numberOfRows != results.rows.count {
            show(results, isReplacing: isReplacing)
        }
        table.selectRowIndexes([index], byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    /// Shows the lines of a file's matches again.
    func refresh(_ file: SearchedFile? = nil) {
        guard let results else {
            return
        }
        let rows = results.rows
        let visible = table.rows(in: table.visibleRect)
        let changed = IndexSet((visible.location ..< NSMaxRange(visible)).filter { index in
            rows.indices.contains(index) && (file == nil || rows[index].file === file)
        })
        table.reloadData(forRowIndexes: changed, columnIndexes: [0])
    }

    func focus() {
        if table.selectedRow < 0, let first = results?.neighbor(of: nil, 1) {
            select(first)
        }
        window?.makeFirstResponder(table)
    }

    // MARK: Expanding and choosing

    fileprivate func expand(_ file: SearchedFile, _ isExpanded: Bool) {
        guard let results, file.isExpanded != isExpanded else {
            return
        }
        results.expand(file, isExpanded)
        show(results, isReplacing: isReplacing)
    }

    fileprivate func toggle(_ row: SearchResults.Row) {
        guard isReplacing else {
            return
        }
        switch row {
        case let .file(file): file.choose(file.isChosen != true)
        case let .match(match, _): match.isChosen.toggle()
        }
        refresh(row.file)
        onChoose?()
    }

    @objc private func doubleClicked() {
        if let row = row(at: table.clickedRow) {
            open(row)
        }
    }

    fileprivate func open(_ row: SearchResults.Row) {
        if case let .file(file) = row {
            expand(file, !file.isExpanded)
        } else {
            onOpen?(row)
        }
    }

    /// Goes to a match's file from it, and folds the file away from there.
    fileprivate func goLeft() {
        switch selected {
        case let .file(file): expand(file, false)
        case let .match(_, file): select(.file(file))
        case nil: break
        }
    }

    fileprivate func goRight() {
        if case let .file(file) = selected {
            if file.isExpanded, let first = file.matches.first {
                select(.match(first, file))
            } else {
                expand(file, true)
            }
        }
    }
}

extension SearchTable: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in _: NSTableView) -> Int {
        results?.rows.count ?? 0
    }

    func tableView(_ table: NSTableView, viewFor _: NSTableColumn?, row index: Int) -> NSView? {
        guard let row = row(at: index) else {
            return nil
        }
        switch row {
        case let .file(file):
            let cell = table.makeView(withIdentifier: SearchedFileCell.identifier, owner: nil) as? SearchedFileCell
                ?? SearchedFileCell()
            cell.onExpand = { [weak self] in self?.expand(file, !file.isExpanded) }
            cell.onChoose = { [weak self] in self?.toggle(row) }
            cell.show(file, isReplacing: isReplacing)
            return cell
        case let .match(match, _):
            let cell = table.makeView(withIdentifier: SearchMatchCell.identifier, owner: nil) as? SearchMatchCell
                ?? SearchMatchCell()
            cell.onChoose = { [weak self] in self?.toggle(row) }
            cell.show(match, isReplacing: isReplacing)
            return cell
        }
    }

    func tableViewSelectionDidChange(_: Notification) {
        if !isReloading {
            onSelect?(selected)
        }
    }
}

/// Adds the keys a table leaves out.
private final class SearchTableView: NSTableView {
    weak var owner: SearchTable?

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard modifiers.isEmpty else {
            super.keyDown(with: event)
            return
        }
        switch event.specialKey {
        case .carriageReturn, .enter: owner?.selected.map { owner?.open($0) }
        case .leftArrow: owner?.goLeft()
        case .rightArrow: owner?.goRight()
        default:
            if event.charactersIgnoringModifiers == " " {
                owner?.selected.map { owner?.toggle($0) }
            } else {
                super.keyDown(with: event)
            }
        }
    }

    override func cancelOperation(_: Any?) {
        owner?.onEscape?()
    }
}
#endif
