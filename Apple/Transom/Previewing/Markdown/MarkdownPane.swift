#if os(macOS)
import AppKit

/// The side of a Markdown file's tab with its preview: the text, which scrolls and zooms, and the find bar above it.
final class MarkdownPane: NSView, ZoomableView {
    private static let scales: ClosedRange<CGFloat> = 0.5 ... 4
    private static let step: CGFloat = 1.15

    let textView: MarkdownTextView
    let scrollView = NSScrollView()
    private(set) lazy var finding = MarkdownFinding(in: self)
    /// The one that finds in the file's own text, for editing.
    weak var findBar: FindBar?
    /// Called when it's zoomed.
    var onZoom: (() -> Void)?
    /// Called when it's scrolled by someone, and not to follow the code.
    var onScroll: (() -> Void)?
    /// Called when the text has another width, so everything in it has moved.
    var onResize: (() -> Void)?
    var onAppearance: (() -> Void)?
    private var isAdjusting = false
    /// Text this long takes longer to lay out than a frame does.
    private static let longText = 40000
    private var waitingToFit: Task<Void, Never>?

    init(_ textView: MarkdownTextView = MarkdownTextView()) {
        self.textView = textView
        super.init(frame: .zero)
        scrollView.hasVerticalScroller = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.allowsMagnification = true
        scrollView.minMagnification = Self.scales.lowerBound
        scrollView.maxMagnification = Self.scales.upperBound
        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true
        addSubview(scrollView)
        // The code has to move in the same frame, so this can't wait for an async sequence.
        NotificationCenter.default.addObserver(
            self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(didMagnify), name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView
        )
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var isFlipped: Bool {
        true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearance?()
    }

    override func layout() {
        super.layout()
        let bar = findBar ?? finding.bar
        let top = bar?.height ?? 0
        bar?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: top)
        let frame = NSRect(x: 0, y: top, width: bounds.width, height: max(bounds.height - top, 0))
        guard scrollView.frame != frame else {
            return
        }
        guard textView.textStorage?.length ?? 0 > Self.longText, scrollView.frame.width != frame.width else {
            keepingTop {
                scrollView.frame = frame
                fit()
            }
            return
        }
        scrollView.frame = frame
        waitingToFit?.cancel()
        waitingToFit = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled, let self {
                keepingTop(fit)
            }
        }
    }

    /// The text is as wide as there's room for at any size, so it never has to be scrolled sideways.
    private func fit() {
        let visible = scrollView.contentView.bounds.size
        if visible.width > 0 {
            textView.fit(width: visible.width, room: visible.height)
        }
    }

    var widestText: CGFloat? {
        get { textView.widestText }
        set {
            if newValue != textView.widestText {
                textView.widestText = newValue
                keepingTop(fit)
            }
        }
    }

    // MARK: Scrolling

    /// How far it's scrolled, and can be.
    var top: CGFloat {
        scrollView.contentView.bounds.minY
    }

    var furthestTop: CGFloat {
        max(textView.frame.height - scrollView.contentView.bounds.height, 0)
    }

    func scroll(to top: CGFloat) {
        isAdjusting = true
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: min(max(top, 0), furthestTop)))
        scrollView.reflectScrolledClipView(clip)
        isAdjusting = false
    }

    @objc private func didScroll() {
        if !isAdjusting {
            onScroll?()
        }
    }

    /// Where some text is, from the top of the view.
    func frame(of range: NSRange) -> NSRect {
        guard let manager = textView.layoutManager, let container = textView.textContainer, range.length > 0,
              NSMaxRange(range) <= textView.textStorage?.length ?? 0 else {
            return .zero
        }
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        return manager.boundingRect(forGlyphRange: glyphs, in: container)
            .offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
    }

    /// Scrolls no further than it takes to show some text.
    func reveal(_ range: NSRange, isAtTop: Bool = false) {
        let frame = frame(of: range), room = scrollView.contentView.bounds.height
        let margin = min(24, room / 8)
        if isAtTop {
            scroll(to: frame.minY - margin)
        } else if frame.minY < top + margin || frame.height > room {
            scroll(to: frame.minY - margin)
        } else if frame.maxY > top + room - margin {
            scroll(to: frame.maxY - room + margin)
        }
    }

    /// The character at the top of what shows, and how far above the top it starts.
    var topText: (place: Int, offset: CGFloat)? {
        guard let manager = textView.layoutManager, let container = textView.textContainer,
              textView.textStorage?.length ?? 0 > 0 else {
            return nil
        }
        let point = NSPoint(x: 0, y: top - textView.textContainerOrigin.y)
        let glyph = manager.glyphIndex(for: point, in: container)
        let place = manager.characterIndexForGlyph(at: glyph)
        return (place, top - frame(of: NSRange(location: place, length: 1)).minY)
    }

    /// Keeps the same text at the top while something changes how it's laid out.
    private func keepingTop(_ change: () -> Void) {
        let before = top > 0 ? topText : nil
        isAdjusting = true
        change()
        isAdjusting = false
        if let before {
            scroll(to: frame(of: NSRange(location: before.place, length: 1)).minY + before.offset)
        }
        onResize?()
    }

    // MARK: Zooming

    var percent: Int {
        Int((scrollView.magnification * 100).rounded())
    }

    func zoom(isIn: Bool) {
        zoom(to: scrollView.magnification * (isIn ? Self.step : 1 / Self.step))
    }

    func showActualSize() {
        zoom(to: 1)
    }

    /// The text always fits its width.
    func zoomToFit() {
        zoom(to: 1)
    }

    private func zoom(to scale: CGFloat) {
        keepingTop {
            scrollView.magnification = min(max(scale, Self.scales.lowerBound), Self.scales.upperBound)
            fit()
        }
        onZoom?()
    }

    @objc private func didMagnify() {
        keepingTop(fit)
        onZoom?()
    }
}
#endif
