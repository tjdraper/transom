#if os(macOS)
import AppKit

/// What a window does as its editors change.
protocol EditorAreaOwner: AnyObject {
    /// One of its editors is being used, and not one elsewhere in the window.
    func areaUsed()
    /// Another tab is in front in the part being used, or another part is.
    func frontChanged()
    /// Something about a tab did, such as its name or whether it's unsaved.
    func changed(_ tab: FileTab)
    /// The cursor or the scroll position of the part being used may have.
    func cursorMoved()
    /// The tabs or the splits are arranged another way.
    func arrangementChanged()
    /// The last tab has gone.
    func areaEmptied()
}

/// A window's editors, split into as many parts as there's room for. There's always at least one part,
/// and one of them is the one being used.
final class EditorArea: NSViewController {
    let workspace: Workspace
    weak var owner: (any EditorAreaOwner)?
    private(set) var active: EditorPart
    private var root: NSView
    private var isRestoring = false

    init(workspace: Workspace) {
        self.workspace = workspace
        let part = EditorPart(workspace: workspace)
        active = part
        root = part
        super.init(nibName: nil, bundle: nil)
        part.area = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override func loadView() {
        view = NSView()
        setRoot(root)
    }

    private func setRoot(_ new: NSView) {
        if new !== root {
            root.removeFromSuperview()
            root = new
        }
        guard isViewLoaded else {
            return
        }
        new.frame = view.bounds
        new.autoresizingMask = [.width, .height]
        view.addSubview(new)
    }

    /// In reading order.
    var parts: [EditorPart] {
        Self.parts(in: root)
    }

    private static func parts(in view: NSView) -> [EditorPart] {
        if let part = view as? EditorPart {
            return [part]
        }
        return (view as? EditorSplit)?.arrangedSubviews.flatMap(parts(in:)) ?? []
    }

    var tabs: [FileTab] {
        parts.flatMap(\.tabs)
    }

    var front: FileTab? {
        active.front
    }

    // MARK: Opening and closing

    /// Shows a file in the part being used, in the tab it has there or in a new one.
    @discardableResult
    func open(_ path: String, at position: EditorPosition? = nil, isPinned: Bool = false) -> FileTab {
        let tab = active.tab(showing: path) ?? {
            let tab = FileTab.opening(path, in: workspace, at: position, isPinned: isPinned)
            active.insert(tab)
            return tab
        }()
        active.show(tab)
        tab.focus()
        return tab
    }

    func close(_ tab: FileTab) {
        guard let part = tab.part, !asksAboutUnsaved(in: tab) else {
            return
        }
        ProjectWindows.shared.remember(tab)
        part.take(tab)
        tab.close()
    }

    /// Closes every tab, when the window goes.
    func closeAll() {
        for tab in tabs {
            ProjectWindows.shared.remember(tab)
            tab.close()
        }
    }

    /// A part whose last tab has gone goes too, and the others take its room. The last part stays.
    func emptied(_ part: EditorPart) {
        guard !isRestoring else {
            return
        }
        guard let split = part.superview as? EditorSplit else {
            owner?.areaEmptied()
            return
        }
        let hadFocus = (view.window?.firstResponder as? NSView)?.isDescendant(of: view) == true
        let all = parts
        let index = all.firstIndex(of: part) ?? 0
        split.remove(part)
        if split.arrangedSubviews.count == 1 {
            collapse(split)
        }
        if active === part {
            activate(all[index == 0 ? 1 : index - 1])
        }
        // Moving a view to another split takes the keyboard from it.
        if hadFocus {
            active.front?.focus()
        }
        owner?.arrangementChanged()
    }

    /// Puts a split's only view in the split's own place.
    private func collapse(_ split: EditorSplit) {
        let left = split.arrangedSubviews[0]
        left.removeFromSuperview()
        guard let outer = split.superview as? EditorSplit else {
            setRoot(left)
            return
        }
        // It goes the same way as the one around it, so its views belong there.
        if let inner = left as? EditorSplit, inner.isSideBySide == outer.isSideBySide {
            let views = inner.arrangedSubviews
            views.forEach { $0.removeFromSuperview() }
            outer.replace(split, with: views, shares: inner.shares)
        } else {
            outer.replace(split, with: [left])
        }
    }

    // MARK: Splitting

    /// Makes a part beside another, with a tab in it.
    @discardableResult
    func split(_ part: EditorPart, to edge: EditorEdge, showing tab: FileTab) -> EditorPart {
        let new = makePart()
        // Its first tab goes in before the part is on screen, so an empty one never shows.
        new.insert(tab)
        if let split = part.superview as? EditorSplit, split.isSideBySide == edge.isSideBySide {
            split.insert(new, beside: part, isAfter: edge.isAfter)
        } else {
            let outer = part.superview as? EditorSplit
            let split = makeSplit(isSideBySide: edge.isSideBySide)
            if let outer {
                outer.replace(part, with: [split])
            } else {
                part.removeFromSuperview()
                setRoot(split)
            }
            split.setViews(edge.isAfter ? [part, new] : [new, part], shares: [1, 1])
        }
        new.show(tab)
        new.focus()
        owner?.arrangementChanged()
        return new
    }

    /// Shows the same file on both sides, from the same place.
    func splitCopying(_ tab: FileTab, to edge: EditorEdge) {
        guard let part = tab.part, part.hasRoomToSplit(to: edge) else {
            NSSound.beep()
            return
        }
        split(part, to: edge, showing: copy(of: tab))
    }

    private func copy(of tab: FileTab) -> FileTab {
        FileTab(tab.path, in: workspace, at: tab.position, showing: tab.previewMode)
    }

    private func makePart() -> EditorPart {
        let part = EditorPart(workspace: workspace)
        part.area = self
        return part
    }

    private func makeSplit(isSideBySide: Bool) -> EditorSplit {
        let split = EditorSplit(isSideBySide: isSideBySide)
        split.onResize = { [weak self] in
            self?.owner?.arrangementChanged()
        }
        return split
    }
}

// MARK: - Dropping

extension EditorArea {
    /// Takes a tab dragged from this window or another of the project's: by an edge, into a new part
    /// there, and otherwise into the part itself.
    func drop(_ tab: FileTab, on part: EditorPart, at edge: EditorEdge?, copies: Bool, index: Int? = nil) {
        guard let edge else {
            put(tab, in: part, at: index, copies: copies)
            return
        }
        // Moving a part's only tab beside itself would change nothing, so it's shown on both sides.
        if copies || (tab.part === part && part.tabs.count == 1) {
            split(part, to: edge, showing: copy(of: tab))
        } else {
            tab.part?.take(tab)
            split(part, to: edge, showing: tab)
        }
        view.window?.makeKeyAndOrderFront(nil)
    }

    /// Opens files dragged from the tree: by an edge, in a new part there, and otherwise in the part
    /// itself. The last one ends up in front.
    func drop(_ files: [String], on part: EditorPart, at edge: EditorEdge?, index: Int? = nil) {
        var part = part
        var files = files[...]
        if let edge, let first = files.popFirst() {
            part = split(part, to: edge, showing: FileTab.opening(first, in: workspace))
        }
        for (offset, path) in files.enumerated() {
            let tab = part.tab(showing: path) ?? {
                let tab = FileTab.opening(path, in: workspace)
                part.insert(tab, at: index.map { $0 + offset })
                return tab
            }()
            part.show(tab)
        }
        part.focus()
        view.window?.makeKeyAndOrderFront(nil)
    }

    private func put(_ tab: FileTab, in part: EditorPart, at index: Int?, copies: Bool) {
        if tab.part === part {
            if let index, !copies {
                part.move(tab, to: index)
            }
        } else if let twin = part.tab(showing: tab.path) {
            // A part has one tab for each file, so this one goes to it.
            if !copies {
                let position = tab.position
                tab.part?.take(tab)
                tab.close()
                if let position {
                    twin.go(to: position)
                }
            }
            part.show(twin)
        } else {
            let moved = copies ? copy(of: tab) : tab
            if !copies {
                tab.part?.take(tab)
            }
            part.insert(moved, at: index ?? part.tabs.count)
            part.show(moved)
        }
        part.focus()
        view.window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - The part being used

extension EditorArea {
    func activate(_ part: EditorPart) {
        owner?.areaUsed()
        guard active !== part else {
            return
        }
        active = part
        parts.forEach { $0.tabBar.update() }
        frontChanged(in: part)
    }

    /// Goes to the next part, or the one before, starting over at the end.
    func focusNeighbor(_ step: Int) {
        let parts = parts
        guard let index = parts.firstIndex(of: active) else {
            return
        }
        parts[(index + step + parts.count) % parts.count].focus()
    }

    // MARK: What the parts say

    func frontChanged(in part: EditorPart) {
        guard !isRestoring else {
            return
        }
        if part === active {
            owner?.frontChanged()
        }
        owner?.arrangementChanged()
    }

    func tabsChanged() {
        if !isRestoring {
            owner?.arrangementChanged()
        }
    }

    func changed(_ tab: FileTab) {
        owner?.changed(tab)
    }

    func cursorMoved(in part: EditorPart) {
        if part === active {
            owner?.cursorMoved()
        }
    }
}

// MARK: - Relaunching

extension EditorArea {
    var record: EditorAreaRecord {
        record(of: root)
    }

    private func record(of view: NSView) -> EditorAreaRecord {
        if let split = view as? EditorSplit {
            return .split(EditorAreaRecord.SplitRecord(
                isSideBySide: split.isSideBySide, shares: split.shares.map { Double($0) },
                parts: split.arrangedSubviews.map(record(of:))
            ))
        }
        guard let part = view as? EditorPart else {
            return .part(EditorAreaRecord.PartRecord())
        }
        return .part(EditorAreaRecord.PartRecord(
            tabs: part.tabs.map(\.record),
            front: part.front.flatMap(part.index(of:)), isActive: part.isActive
        ))
    }

    func restore(_ record: EditorAreaRecord) {
        isRestoring = true
        var restoredActive: EditorPart?
        setRoot(makeView(for: record, active: &restoredActive))
        active = restoredActive ?? parts[0]
        parts.forEach { $0.tabBar.update() }
        isRestoring = false
        owner?.frontChanged()
    }

    private func makeView(for record: EditorAreaRecord, active: inout EditorPart?) -> NSView {
        switch record {
        case let .split(record) where record.parts.count > 1 && record.parts.count == record.shares.count:
            let split = makeSplit(isSideBySide: record.isSideBySide)
            var views: [NSView] = []
            for part in record.parts {
                views.append(makeView(for: part, active: &active))
            }
            split.setViews(views, shares: record.shares.map { CGFloat(max($0, 0.01)) })
            return split
        case let .split(record):
            return record.parts.first.map { makeView(for: $0, active: &active) } ?? makePart()
        case let .part(record):
            let part = makePart()
            for tab in record.tabs {
                part.insert(
                    FileTab(
                        tab.path, in: workspace, at: tab.position, isPinned: tab.isPinned,
                        showing: tab.preview ?? .code, isReturning: true, scratch: tab.scratch
                    ), at: part.tabs.count
                )
            }
            if let front = record.front, part.tabs.indices.contains(front) {
                part.show(part.tabs[front])
            }
            if record.isActive {
                active = part
            }
            return part
        }
    }
}
#endif
