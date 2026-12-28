#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Scrolls with a real `NSScrollView` whose document is empty, and draws the text beneath it.
final class MacEditorView: NSView {
    let model: EditorModel
    let canvas: MacTextCanvas
    let scrollView = NSScrollView()
    private let spacer = FlippedView()
    private var isAdjusting = false

    override var isFlipped: Bool { true }

    init(model: EditorModel) {
        self.model = model
        canvas = MacTextCanvas(model: model)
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
            self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        model.onHighlightingChange = { [weak self] in self?.refresh() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        canvas.frame = scrollView.contentView.frame
        refresh()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit is NSScroller ? hit : (hit == nil ? nil : canvas)
    }

    var isWrapping: Bool {
        get { canvas.surface.isWrapping }
        set {
            canvas.surface.isWrapping = newValue
            scrollView.hasHorizontalScroller = !newValue
            scrollView.tile()
            canvas.frame = scrollView.contentView.frame
            refresh()
        }
    }

    @objc private func didScroll() {
        guard !isAdjusting else { return }
        draw(from: scrollView.contentView.bounds.origin)
    }

    /// Lays out again after a change, keeping the same text at the top.
    func refresh(revealing offset: transom.ByteOffset? = nil) {
        let surface = canvas.surface
        surface.size = canvas.bounds.size
        surface.updateMetrics()
        updateContentSize()
        var origin = scrollView.contentView.bounds.origin
        if surface.isWrapping {
            origin.x = 0
        }
        let isPulledPastTop = origin.y < 0
        if !isPulledPastTop {
            origin.y = model.document.anchoredTopRow() * surface.font.rowHeight
        }
        if let offset {
            origin = revealing(offset, from: origin)
        }
        draw(from: origin)
    }

    private func draw(from requested: NSPoint) {
        let surface = canvas.surface
        let rowHeight = surface.font.rowHeight
        let topRow = surface.layout(topRow: requested.y / rowHeight, scrollX: max(requested.x, 0))
        updateContentSize()
        let settled = NSPoint(x: requested.x, y: topRow * rowHeight)
        if abs(settled.y - scrollView.contentView.bounds.origin.y) > 0.001 || settled.x != scrollView.contentView.bounds.origin.x {
            isAdjusting = true
            scrollView.contentView.setBoundsOrigin(settled)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            isAdjusting = false
        }
    }

    private func updateContentSize() {
        let surface = canvas.surface
        // The part beside the scrollers, which take up room when they're always shown.
        let visible = scrollView.contentView.bounds.size
        let size = NSSize(
            width: surface.isWrapping ? visible.width : max(surface.contentWidth, visible.width),
            height: max(surface.contentHeight + visible.height / 2, visible.height))
        if spacer.frame.size != size {
            isAdjusting = true
            spacer.setFrameSize(size)
            isAdjusting = false
        }
    }

    private func revealing(_ offset: transom.ByteOffset, from origin: NSPoint) -> NSPoint {
        let surface = canvas.surface
        let position = model.document.position(offset)
        let rowHeight = surface.font.rowHeight
        let top = CGFloat(position.row) * rowHeight
        var result = origin
        let margin = rowHeight * 2
        if top < origin.y + margin {
            result.y = max(top - margin, 0)
        } else if top + rowHeight + margin > origin.y + canvas.bounds.height {
            result.y = top + rowHeight + margin - canvas.bounds.height
        }
        if !surface.isWrapping {
            let visibleWidth = canvas.bounds.width - surface.textLeft
            if position.x < origin.x + 20 {
                result.x = max(position.x - 80, 0)
            } else if position.x > origin.x + visibleWidth - 40 {
                result.x = position.x - visibleWidth + 120
            }
        }
        return result
    }

    func scrollRows(_ rows: Double) {
        let clip = scrollView.contentView
        let limit = max(spacer.frame.height - clip.bounds.height, 0)
        let target = min(max(clip.bounds.origin.y + rows * canvas.surface.font.rowHeight, 0), limit)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: target))
        scrollView.reflectScrolledClipView(clip)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
#endif
