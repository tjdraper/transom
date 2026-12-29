#if os(macOS)
import AppKit

/// Editors side by side, or one above the other, with a divider to drag between each. One of them can be
/// a split the other way.
final class EditorSplit: NSSplitView {
    /// How much of the room each has, which add up to 1. The views follow these, so they keep their
    /// proportions through any resizing, and through having no size at all while a window comes back.
    private(set) var shares: [CGFloat] = []
    var onResize: (() -> Void)?
    // A split view asks its delegate what it can do, so being its own would never end.
    private let rules = EditorSplitRules()

    init(isSideBySide: Bool) {
        super.init(frame: .zero)
        isVertical = isSideBySide
        dividerStyle = .thin
        delegate = rules
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    var isSideBySide: Bool {
        isVertical
    }

    func setViews(_ views: [NSView], shares: [CGFloat]) {
        for view in arrangedSubviews where !views.contains(view) {
            view.removeFromSuperview()
        }
        for (index, view) in views.enumerated() where !arrangedSubviews.indices.contains(index)
            || arrangedSubviews[index] !== view {
            insertArrangedSubview(view, at: index)
        }
        let total = shares.reduce(0, +)
        self.shares = shares.map { $0 / max(total, .leastNonzeroMagnitude) }
        layOutViews()
    }

    /// Puts a view beside another, which gives it half of its room.
    func insert(_ view: NSView, beside other: NSView, isAfter: Bool) {
        guard let index = arrangedSubviews.firstIndex(of: other) else {
            return
        }
        var views = arrangedSubviews
        var shares = shares
        shares[index] /= 2
        shares.insert(shares[index], at: index)
        views.insert(view, at: isAfter ? index + 1 : index)
        setViews(views, shares: shares)
    }

    /// Puts views in the place of one, dividing its room among them.
    func replace(_ old: NSView, with views: [NSView], shares newShares: [CGFloat] = [1]) {
        guard let index = arrangedSubviews.firstIndex(of: old) else {
            return
        }
        var all = arrangedSubviews
        var shares = shares
        let room = shares[index]
        all.replaceSubrange(index ... index, with: views)
        shares.replaceSubrange(index ... index, with: newShares.map { $0 * room })
        setViews(all, shares: shares)
    }

    /// Takes a view away. Those beside it share its room.
    func remove(_ view: NSView) {
        guard let index = arrangedSubviews.firstIndex(of: view) else {
            return
        }
        var shares = shares
        shares.remove(at: index)
        setViews(arrangedSubviews.filter { $0 !== view }, shares: shares)
    }

    fileprivate var length: CGFloat {
        let whole = isVertical ? bounds.width : bounds.height
        return whole - dividerThickness * CGFloat(max(arrangedSubviews.count - 1, 0))
    }

    fileprivate func layOutViews() {
        guard length > 0, shares.count == arrangedSubviews.count else {
            return
        }
        var start: CGFloat = 0
        var end: CGFloat = 0
        for (index, view) in arrangedSubviews.enumerated() {
            end += shares[index] * length
            let isLast = index == arrangedSubviews.count - 1
            let size = max((isLast ? length : end.rounded()) - start, 0)
            let origin = start + CGFloat(index) * dividerThickness
            view.frame = isVertical
                ? NSRect(x: origin, y: 0, width: size, height: bounds.height)
                : NSRect(x: 0, y: origin, width: bounds.width, height: size)
            start += size
        }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    /// Takes the views' sizes when someone has moved a divider. Taking them after every layout would let
    /// rounding change the shares a little each time.
    fileprivate func takeMovedDividers() {
        guard length > 0, shares.count == arrangedSubviews.count else {
            return
        }
        let sizes = arrangedSubviews.map { isVertical ? $0.frame.width : $0.frame.height }
        guard zip(sizes, shares).contains(where: { abs($0 - $1 * length) > 1 }) else {
            return
        }
        shares = sizes.map { $0 / length }
        onResize?()
    }
}

private final class EditorSplitRules: NSObject, NSSplitViewDelegate {
    func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize _: NSSize) {
        (splitView as? EditorSplit)?.layOutViews()
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        (notification.object as? EditorSplit)?.takeMovedDividers()
    }

    func splitView(
        _ splitView: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt index: Int
    ) -> CGFloat {
        proposed + EditorPart.smallest(splitView.arrangedSubviews[index], isWidth: splitView.isVertical)
    }

    func splitView(
        _ splitView: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt index: Int
    ) -> CGFloat {
        proposed - EditorPart.smallest(splitView.arrangedSubviews[index + 1], isWidth: splitView.isVertical)
    }

    /// A thin divider is easier to catch with some room on both sides.
    func splitView(
        _ splitView: NSSplitView, effectiveRect rect: NSRect, forDrawnRect _: NSRect, ofDividerAt _: Int
    ) -> NSRect {
        rect.insetBy(dx: splitView.isVertical ? -3 : 0, dy: splitView.isVertical ? 0 : -3)
    }
}
#endif
