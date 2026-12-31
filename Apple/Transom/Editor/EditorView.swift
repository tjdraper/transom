#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Scrolls with a real `NSScrollView` whose document is empty, and draws the text beneath it.
final class EditorView: NSView {
    let canvas: EditorCanvas
    let scrollView = NSScrollView()
    private let spacer = FlippedView()
    private var isAdjusting = false
    /// Called when the cursor or the scroll position may have moved.
    var onMove: (() -> Void)?
    /// Called when it gets the keyboard.
    var onFocus: (() -> Void)?
    private var isStale = false
    private(set) lazy var finding = EditorFinding(of: self)

    override var isFlipped: Bool { true }

    init(file: OpenFile) {
        canvas = EditorCanvas(file: file)
        super.init(frame: .zero)
        canvas.editor = self
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = spacer
        scrollView.contentView.postsBoundsChangedNotifications = true
        addSubview(canvas)
        addSubview(scrollView)
        // The text has to move in the same frame as the scroller, so this can't wait for an async sequence.
        NotificationCenter.default.addObserver(
            self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("Not used from a nib") }

    override func layout() {
        super.layout()
        let top = finding.bar?.height ?? 0
        finding.bar?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: top)
        scrollView.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(bounds.height - top, 0))
        canvas.frame = scrollView.convert(scrollView.contentView.frame, to: self)
        refresh()
    }

    /// Shows how files look now, after that was changed.
    func displayChanged() {
        canvas.oldLines?.close()
        let oldWidth = canvas.surface.font.cellWidth
        canvas.surface.displayChanged()
        canvas.surface.theme = .current(for: canvas)
        keepColumns(widerBy: canvas.surface.font.cellWidth / oldWidth)
        window?.invalidateCursorRects(for: canvas)
        textChanged()
    }

    /// Stays as many columns to the right as it was, in a font that's wider or narrower.
    private func keepColumns(widerBy ratio: CGFloat) {
        let origin = scrollView.contentView.bounds.origin
        guard ratio != 1, origin.x > 0 else {
            return
        }
        isAdjusting = true
        scrollView.contentView.setBoundsOrigin(NSPoint(x: origin.x * ratio, y: origin.y))
        isAdjusting = false
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if let bar = finding.bar, hit?.isDescendant(of: bar) == true {
            return hit
        }
        return hit is NSScroller ? hit : (hit == nil ? nil : canvas)
    }

    @objc private func didScroll() {
        guard !isAdjusting else { return }
        canvas.oldLines?.close()
        draw(from: scrollView.contentView.bounds.origin)
        onMove?()
    }

    /// Lays out again after a change, keeping the same text at the top.
    func refresh(revealing offset: transom.ByteOffset? = nil, isFarAway: Bool = false) {
        isStale = false
        canvas.closeOldLinesIfStale()
        let surface = canvas.surface
        surface.size = canvas.bounds.size
        surface.rulerColumn = canvas.file.rulerColumn(orElse: surface.display.rulerColumn)
        surface.isNewToGit = canvas.file.isNewToGit
        if let offset {
            canvas.textView.unfoldAround(offset)
        }
        surface.updateMetrics()
        surface.updateBrackets()
        updateContentSize()
        var origin = scrollView.contentView.bounds.origin
        let isPulledPastTop = origin.y < 0
        if !isPulledPastTop {
            origin.y = canvas.textView.anchoredTopRow() * surface.font.rowHeight
        }
        if let offset {
            origin = revealing(offset, from: origin, isFarAway: isFarAway)
        }
        if canvas.textView.isWrapped() {
            origin.x = 0
        }
        draw(from: origin)
        onMove?()
    }

    var position: EditorPosition {
        canvas.textView.editorPosition(in: canvas.document)
    }

    /// Shows a change made elsewhere, or waits until it's on screen again.
    func textChanged() {
        if window?.isVisible == true {
            refresh()
        } else {
            isStale = true
        }
    }

    func refreshIfStale() {
        if isStale {
            refresh()
        }
    }

    private func draw(from requested: NSPoint) {
        let surface = canvas.surface
        let rowHeight = surface.font.rowHeight
        let topRow = surface.layout(topRow: requested.y / rowHeight, scrollX: max(requested.x, 0))
        updateContentSize()
        let settled = NSPoint(x: requested.x, y: topRow * rowHeight)
        let current = scrollView.contentView.bounds.origin
        if abs(settled.y - current.y) > 0.001 || settled.x != current.x {
            isAdjusting = true
            scrollView.contentView.setBoundsOrigin(settled)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            isAdjusting = false
        }
        canvas.file.parseIfNeeded()
        canvas.file.compareIfNeeded()
        canvas.file.want(surface.firstMissingLine)
        finding.startIfNeeded()
    }

    private func updateContentSize() {
        let surface = canvas.surface
        if scrollView.hasHorizontalScroller == canvas.textView.isWrapped() {
            scrollView.hasHorizontalScroller.toggle()
            // Its room goes to the text, or comes from it.
            needsLayout = true
        }
        // The part beside the scrollers, which take up room when they're always shown.
        let visible = scrollView.contentView.bounds.size
        let size = NSSize(
            width: max(surface.contentWidth, visible.width),
            height: max(surface.contentHeight + visible.height / 2, visible.height))
        if spacer.frame.size != size {
            isAdjusting = true
            spacer.setFrameSize(size)
            isAdjusting = false
        }
    }

    private func revealing(_ offset: transom.ByteOffset, from origin: NSPoint, isFarAway: Bool) -> NSPoint {
        let surface = canvas.surface
        let position = canvas.textView.position(offset)
        let rowHeight = surface.font.rowHeight
        let top = CGFloat(position.row) * rowHeight
        var result = origin
        let margin = rowHeight * 2
        let isOutside = top < origin.y + margin || top + rowHeight + margin > origin.y + canvas.bounds.height
        if isFarAway, isOutside {
            result.y = max(top - canvas.bounds.height / 3, 0)
        } else if top < origin.y + margin {
            result.y = max(top - margin, 0)
        } else if top + rowHeight + margin > origin.y + canvas.bounds.height {
            result.y = top + rowHeight + margin - canvas.bounds.height
        }
        let visibleWidth = canvas.bounds.width - surface.textLeft
        if position.x < origin.x + 20 {
            result.x = max(position.x - 80, 0)
        } else if position.x > origin.x + visibleWidth - 40 {
            result.x = position.x - visibleWidth + 120
        }
        return result
    }

    func scrollRows(_ rows: Double) {
        scroll(by: CGSize(width: 0, height: rows * canvas.surface.font.rowHeight))
    }

    func scroll(by distance: CGSize) {
        let clip = scrollView.contentView
        let origin = clip.bounds.origin
        let limit = CGPoint(
            x: max(spacer.frame.width - clip.bounds.width, 0), y: max(spacer.frame.height - clip.bounds.height, 0)
        )
        clip.scroll(to: NSPoint(
            x: min(max(origin.x + distance.width, 0), limit.x), y: min(max(origin.y + distance.height, 0), limit.y)
        ))
        scrollView.reflectScrolledClipView(clip)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
#endif
