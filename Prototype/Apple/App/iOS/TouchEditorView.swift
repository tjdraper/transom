#if os(iOS)
import CxxStdlib
import TransomCore
import UIKit

/// Scrolls with a real `UIScrollView` whose content is empty, and draws the text beneath its indicators.
final class TouchEditorView: UIView, UIScrollViewDelegate {
    let model: EditorModel
    let canvas: TouchTextCanvas
    let scrollView = UIScrollView()
    private var isAdjusting = false

    init(model: EditorModel) {
        self.model = model
        canvas = TouchTextCanvas(model: model)
        super.init(frame: .zero)
        canvas.editor = self
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.alwaysBounceVertical = true
        scrollView.isUserInteractionEnabled = false
        scrollView.keyboardDismissMode = .interactive
        addSubview(canvas)
        addSubview(scrollView)
        // The text takes the touches, and the scroll view only its own pan.
        canvas.addGestureRecognizer(scrollView.panGestureRecognizer)
        model.onHighlightingChange = { [weak self] in self?.refresh() }
        keyboardLayoutGuide.followsUndockedKeyboard = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.inset(by: UIEdgeInsets(top: safeAreaInsets.top, left: 0, bottom: 0, right: 0))
        scrollView.frame = area
        canvas.frame = area
        let keyboard = max(area.maxY - keyboardLayoutGuide.layoutFrame.minY, 0)
        if scrollView.contentInset.bottom != keyboard {
            scrollView.contentInset.bottom = keyboard
            scrollView.verticalScrollIndicatorInsets.bottom = keyboard
        }
        refresh()
    }

    var isWrapping: Bool {
        get { canvas.surface.isWrapping }
        set {
            canvas.surface.isWrapping = newValue
            refresh()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isAdjusting else { return }
        draw(from: scrollView.contentOffset)
        canvas.didScroll()
    }

    /// Lays out again after a change, keeping the same text at the top.
    func refresh(revealing offset: transom.ByteOffset? = nil) {
        let surface = canvas.surface
        guard canvas.bounds.width > 0 else { return }
        surface.size = canvas.bounds.size
        surface.updateMetrics()
        updateContentSize()
        var origin = scrollView.contentOffset
        if origin.y >= 0 {
            origin.y = model.document.anchoredTopRow() * surface.font.rowHeight
        }
        if let offset {
            origin = revealing(offset, from: origin)
        }
        draw(from: origin)
    }

    private func draw(from requested: CGPoint) {
        let surface = canvas.surface
        let rowHeight = surface.font.rowHeight
        let topRow = surface.layout(topRow: requested.y / rowHeight, scrollX: requested.x)
        updateContentSize()
        let settled = CGPoint(x: requested.x, y: topRow * rowHeight)
        if abs(settled.y - scrollView.contentOffset.y) > 0.001 || settled.x != scrollView.contentOffset.x {
            isAdjusting = true
            scrollView.contentOffset = settled
            isAdjusting = false
        }
    }

    private func updateContentSize() {
        let surface = canvas.surface
        let size = CGSize(width: surface.contentWidth, height: surface.contentHeight + bounds.height / 3)
        if scrollView.contentSize != size {
            isAdjusting = true
            scrollView.contentSize = size
            isAdjusting = false
        }
    }

    private func revealing(_ offset: transom.ByteOffset, from origin: CGPoint) -> CGPoint {
        let surface = canvas.surface
        let position = model.document.position(offset)
        let rowHeight = surface.font.rowHeight
        let top = CGFloat(position.row) * rowHeight
        let visibleHeight = canvas.bounds.height - scrollView.contentInset.bottom
        var result = origin
        if top < origin.y + rowHeight {
            result.y = max(top - rowHeight, 0)
        } else if top + 2 * rowHeight > origin.y + visibleHeight {
            result.y = top + 2 * rowHeight - visibleHeight
        }
        if !surface.isWrapping {
            let visibleWidth = canvas.bounds.width - surface.textLeft
            if position.x < origin.x + 10 {
                result.x = max(position.x - 40, 0)
            } else if position.x > origin.x + visibleWidth - 20 {
                result.x = position.x - visibleWidth + 60
            }
        }
        return result
    }

    func scrollRows(_ rows: Double) {
        let limit = max(scrollView.contentSize.height - scrollView.bounds.height, 0)
        let target = min(max(scrollView.contentOffset.y + rows * canvas.surface.font.rowHeight, 0), limit)
        scrollView.contentOffset.y = target
    }
}
#endif
