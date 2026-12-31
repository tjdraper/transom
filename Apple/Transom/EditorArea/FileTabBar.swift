#if os(macOS)
import AppKit

/// The tabs above an editor. They look and behave as the system's own window tabs do, which are for
/// projects here.
final class FileTabBar: NSView {
    static let height: CGFloat = 36
    private static let narrowestTab: CGFloat = 144
    private static let margin: CGFloat = 8
    private static let trackInset: CGFloat = 4

    weak var part: EditorPart?
    private let track = FileTabTrack()
    private let scrollView = FileTabScrollView()
    private let strip = FileTabStrip()
    private var views: [FileTabView] = []
    private let lines = FileTabLines()
    // Where a dragged tab would go, which the others make room for.
    private var dropIndex: Int?
    private var dragged: FileTab?

    init() {
        super.init(frame: .zero)
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.verticalScrollElasticity = .none
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = strip
        strip.addSubview(lines)
        scrollView.wantsLayer = true
        scrollView.layer?.masksToBounds = true
        addSubview(track)
        addSubview(scrollView)
        registerForDraggedTypes([.transomFileTab, .transomTreeFile, .transomTreeItem, .fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel(String(localized: "File tabs"))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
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
        let widthChanged = size.width != frame.width
        super.setFrameSize(size)
        layOutTabs(isAnimated: false)
        if widthChanged {
            showFront()
        }
    }

    // MARK: What it shows

    /// Shows the part's tabs, after some came, went, or moved.
    func reload() {
        guard let part else {
            return
        }
        let old = views
        views = part.tabs.map { tab in
            old.first { $0.tab === tab } ?? FileTabView(tab: tab, bar: self)
        }
        for gone in old where !views.contains(gone) {
            gone.removeFromSuperview()
        }
        let new = views.filter { $0.superview == nil }
        new.forEach(strip.addSubview)
        update()
        // One that's new appears in place, and the others move over for it.
        layOutTabs(isAnimated: window != nil && !old.isEmpty, except: new)
        strip.setAccessibilityChildren(views)
        setAccessibilityTabs(views)
    }

    /// Shows what each tab says now.
    func update() {
        guard let part else {
            return
        }
        let names = Dictionary(grouping: part.area?.tabs ?? part.tabs) { $0.path.lastPathComponent }
        for (index, view) in views.enumerated() {
            let name = view.tab.path.lastPathComponent
            // Two tabs on the same file don't need telling apart.
            let isRepeated = Set((names[name] ?? []).map(\.path)).count > 1
            let folder = view.tab.path.parentPath.lastPathComponent
            view.show(
                isRepeated ? "\(name) — \(folder)" : name, isFront: view.tab === part.front, isInUse: part.isActive,
                shortcut: part.shortcut(ofTabAt: index)?.symbols
            )
        }
        showLines()
    }

    /// Scrolls to the tab in front.
    func showFront() {
        update()
        guard let view = views.first(where: { $0.tab === part?.front }) else {
            return
        }
        strip.scrollToVisible(view.frame.insetBy(dx: -20, dy: 0))
    }

    private var tabWidth: CGFloat {
        let count = CGFloat(max(slots.count, 1))
        let room = track.frame.width
        return max(Self.narrowestTab, (room / count).rounded(.down))
    }

    /// The tabs in their places, without one that's being dragged. There's nothing where that would go.
    private var slots: [FileTabView?] {
        var slots: [FileTabView?] = views
        if let dropIndex {
            slots.insert(nil, at: min(dropIndex, slots.count))
        }
        return slots.filter { $0 == nil || $0?.tab !== dragged }
    }

    private func layOutTabs(isAnimated: Bool, except placed: [FileTabView] = []) {
        track.frame = bounds.insetBy(dx: Self.margin, dy: Self.trackInset)
        scrollView.frame = track.frame
        scrollView.layer?.cornerRadius = track.frame.height / 2
        let width = tabWidth
        let count = CGFloat(slots.count)
        strip.setFrameSize(NSSize(
            width: max(width * count, track.frame.width), height: track.frame.height
        ))
        lines.frame = strip.bounds
        lines.lay(out: slots.count, tabWidth: width)
        showLines()
        var slot = 0
        var frames: [(FileTabView, NSRect)] = []
        for (index, view) in views.enumerated() {
            if index == dropIndex {
                slot += 1
            }
            let x = CGFloat(slot) * width
            frames.append((view, NSRect(x: x, y: 0, width: width, height: track.frame.height).insetBy(dx: 2, dy: 2)))
            if view.tab !== dragged {
                slot += 1
            }
        }
        guard isAnimated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            frames.forEach { $0.0.frame = $0.1 }
            return
        }
        for (view, frame) in frames where placed.contains(view) {
            view.frame = frame
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for (view, frame) in frames where !placed.contains(view) {
                view.animator().frame = frame
            }
        }
    }

    func showLines() {
        lines.show(between: slots.map { view in
            view.map { $0.isHovered || $0.tab === part?.front } ?? true
        })
    }

    /// Moves the keyboard to the tab beside one.
    func focusNeighbor(of view: FileTabView, _ step: Int) {
        guard let index = views.firstIndex(of: view), views.indices.contains(index + step) else {
            return
        }
        window?.makeFirstResponder(views[index + step])
        strip.scrollToVisible(views[index + step].frame)
    }

    // MARK: Dragging

    /// Leaves room for a tab where it was while it's being dragged.
    func beganDragging(_ view: FileTabView) {
        dragged = view.tab
        dropIndex = views.firstIndex(of: view)
        view.isHidden = true
    }

    /// Closes the room it left, once it's away from the bar. A quick drag can leave without the bar being
    /// told of it.
    func draggedAway(to point: NSPoint) {
        guard dropIndex != nil, let window,
              !bounds.contains(convert(window.convertPoint(fromScreen: point), from: nil)) else {
            return
        }
        dropIndex = nil
        layOutTabs(isAnimated: true)
    }

    func endedDragging(_ view: FileTabView) {
        dragged = nil
        dropIndex = nil
        view.isHidden = false
        layOutTabs(isAnimated: true, except: [view])
    }
}

// MARK: - Dropping a tab, or files from the tree or elsewhere

extension FileTabBar {
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let part else {
            return []
        }
        let tab = FileTabDrag.tab(from: sender)
        let outside = tab == nil ? OutsideDrop(sender, on: part.workspace) : nil
        if let outside, !outside.belongsHere {
            return outside.operation
        }
        let isFromTree = !FileTreePane.files(in: sender, from: part.workspace).isEmpty
        guard outside != nil || isFromTree || tab?.workspace === part.workspace else {
            return []
        }
        scrollIfNearEnd(sender)
        let index = index(at: sender)
        if dropIndex != index {
            dropIndex = index
            layOutTabs(isAnimated: true)
        }
        guard let tab else {
            return outside?.operation ?? .generic
        }
        return FileTabDrag.isCopying(sender) && tab.part !== part ? .copy : .move
    }

    override func draggingExited(_: (any NSDraggingInfo)?) {
        dropIndex = nil
        layOutTabs(isAnimated: true)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let part else {
            return false
        }
        let files = FileTreePane.files(in: sender, from: part.workspace)
        if !files.isEmpty {
            let index = index(at: sender)
            dropIndex = nil
            part.area?.drop(files, on: part, at: nil, index: index)
            // A file that has a tab already adds none, so the room made for one has to close.
            layOutTabs(isAnimated: true)
            return true
        }
        if let outside = OutsideDrop(sender, on: part.workspace) {
            outside.open(in: part, at: nil, index: outside.belongsHere ? index(at: sender) : nil)
            dropIndex = nil
            layOutTabs(isAnimated: true)
            return true
        }
        guard let tab = FileTabDrag.tab(from: sender), tab.workspace === part.workspace else {
            return false
        }
        let index = index(at: sender)
        dropIndex = nil
        part.area?.drop(
            tab, on: part, at: nil, copies: FileTabDrag.isCopying(sender) && tab.part !== part, index: index
        )
        return true
    }

    /// Which tab the dragged one would go before, among all of them.
    private func index(at sender: any NSDraggingInfo) -> Int {
        let x = strip.convert(sender.draggingLocation, from: nil).x
        let slot = max(Int(x / tabWidth), 0)
        var index = 0
        var passed = 0
        while index < views.count, passed < slot || views[index].tab === dragged {
            passed += views[index].tab === dragged ? 0 : 1
            index += 1
        }
        return index
    }

    private func scrollIfNearEnd(_ sender: any NSDraggingInfo) {
        let x = convert(sender.draggingLocation, from: nil).x
        let step: CGFloat = x < 30 ? -12 : (x > bounds.width - 30 ? 12 : 0)
        guard step != 0 else {
            return
        }
        let clip = scrollView.contentView
        let farthest = max(strip.frame.width - clip.bounds.width, 0)
        clip.scroll(to: NSPoint(x: min(max(clip.bounds.minX + step, 0), farthest), y: 0))
    }
}

/// The rounded strip the tabs lie in.
private final class FileTabTrack: NSView {
    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        layer?.cornerRadius = bounds.height / 2
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.systemFill.cgColor
    }
}

private final class FileTabStrip: NSView {
    override var isFlipped: Bool {
        true
    }
}

/// Scrolls the tabs with an ordinary mouse's wheel too, which only goes up and down.
private final class FileTabScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        guard !event.hasPreciseScrollingDeltas, event.scrollingDeltaX == 0, let documentView else {
            super.scrollWheel(with: event)
            return
        }
        let farthest = max(documentView.frame.width - contentView.bounds.width, 0)
        let x = contentView.bounds.minX - event.scrollingDeltaY * 20
        contentView.scroll(to: NSPoint(x: min(max(x, 0), farthest), y: 0))
    }
}
#endif
