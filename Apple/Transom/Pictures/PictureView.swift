#if os(macOS)
import AppKit

/// Something in a tab with the zoom commands.
protocol ZoomableView: NSView {
    var percent: Int { get }
    func zoom(isIn: Bool)
    func showActualSize()
    func zoomToFit()
}

/// Shows an image in a tab, which can be zoomed.
final class PictureView: NSScrollView, ZoomableView {
    private static let scales: ClosedRange<CGFloat> = 0.02 ... 40
    private static let step: CGFloat = 1.5

    /// Called when it gets the keyboard.
    var onFocus: (() -> Void)?
    var onZoom: (() -> Void)?
    private let image = NSImageView()
    private let backdrop = CheckeredView()
    /// Whether it's kept as large as there's room for.
    private var isFitting = true

    init() {
        super.init(frame: .zero)
        contentView = CenteringClipView()
        contentView.drawsBackground = true
        contentView.backgroundColor = .underPageBackgroundColor
        backdrop.addSubview(image)
        documentView = backdrop
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = Self.scales.lowerBound
        maxMagnification = Self.scales.upperBound
        image.imageScaling = .scaleAxesIndependently
        image.animates = true
        image.setAccessibilityLabel(String(localized: "Image"))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private var size = NSSize.zero
    private var isDrawing = false

    func show(_ shown: Picture.Shown) {
        guard image.image !== shown.image else {
            return
        }
        image.image = shown.image
        let isAnotherSize = size != shown.size
        size = shown.size
        isDrawing = shown.isDrawing
        if isAnotherSize {
            layOutImage()
        }
        if isAnotherSize, isFitting {
            zoomToFit()
        }
    }

    // One of its pixels is one of the screen's, so it's as sharp as it can be at 100%.
    private func layOutImage() {
        let scale = isDrawing ? 1 : window?.backingScaleFactor ?? 2
        let size = NSSize(width: size.width / scale, height: size.height / scale)
        backdrop.setFrameSize(size)
        image.frame = NSRect(origin: .zero, size: size)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        layOutImage()
        if isFitting {
            zoomToFit()
        }
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if isFitting {
            zoomToFit()
        }
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func becomeFirstResponder() -> Bool {
        onFocus?()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    override func magnify(with event: NSEvent) {
        isFitting = false
        super.magnify(with: event)
        onZoom?()
    }

    override func smartMagnify(with _: NSEvent) {
        if isFitting {
            showActualSize()
        } else {
            zoomToFit()
        }
    }

    // MARK: Zooming

    var percent: Int {
        Int((magnification * 100).rounded())
    }

    func zoom(isIn: Bool) {
        zoom(to: magnification * (isIn ? Self.step : 1 / Self.step))
    }

    func showActualSize() {
        zoom(to: 1)
    }

    /// Never larger than it is, apart from a drawing, which stays sharp at any size.
    func zoomToFit() {
        let size = backdrop.frame.size
        guard size.width > 0, size.height > 0, frame.width > 0, frame.height > 0 else {
            return
        }
        let largest = min(frame.width / size.width, frame.height / size.height)
        zoom(to: isDrawing ? largest * 0.9 : min(1, largest))
        isFitting = true
    }

    private func zoom(to scale: CGFloat) {
        isFitting = false
        let visible = documentVisibleRect
        setMagnification(
            min(max(scale, Self.scales.lowerBound), Self.scales.upperBound),
            centeredAt: NSPoint(x: visible.midX, y: visible.midY)
        )
        onZoom?()
    }
}

/// Keeps an image that's smaller than its view in the middle.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let size = documentView?.frame.size else {
            return rect
        }
        if rect.width > size.width {
            rect.origin.x = (size.width - rect.width) / 2
        }
        if rect.height > size.height {
            rect.origin.y = (size.height - rect.height) / 2
        }
        return rect
    }
}

/// Shows through where an image is clear, light or dark, so neither kind of image disappears.
final class CheckeredView: NSView {
    private static let square: CGFloat = 8

    override func draw(_ dirty: NSRect) {
        // The squares stay the same size on screen, however far it's zoomed.
        let square = Self.square / max(enclosingScrollView?.magnification ?? 1, 0.01)
        let area = dirty.intersection(bounds)
        // While it zooms, macOS can ask for a part outside it, and then this is infinitely far away.
        guard !area.isEmpty else {
            return
        }
        NSColor.textBackgroundColor.setFill()
        area.fill()
        NSColor.quaternaryLabelColor.setFill()
        var squares: [NSRect] = []
        for row in Int(area.minY / square) ..< Int((area.maxY / square).rounded(.up)) {
            for column in Int(area.minX / square) ..< Int((area.maxX / square).rounded(.up))
                where (row + column).isMultiple(of: 2) {
                squares.append(NSRect(
                    x: CGFloat(column) * square, y: CGFloat(row) * square, width: square, height: square
                ).intersection(bounds))
            }
        }
        squares.fill(using: .sourceOver)
    }
}
#endif
