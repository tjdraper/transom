#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// An SVG's drawing, beside its code or in place of it. It follows what's typed, saved or not.
final class SVGPreview: NSSplitView {
    let picture = PictureView()
    var onFocus: (() -> Void)?
    var onZoom: (() -> Void)?
    private let file: OpenFile
    // AppKit never returns when a split view is its own delegate.
    private let limits = PreviewLimits()
    private let pane = NSView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private var drawnText: transom.Rope?
    private var drawnScale: CGFloat = 0
    private var isDrawing = false
    // Another try would only leave one more behind that never ends.
    private var isStuck = false
    private(set) var size: NSSize?

    init(of file: OpenFile) {
        self.file = file
        super.init(frame: .zero)
        isVertical = true
        dividerStyle = .thin
        delegate = limits
        picture.onFocus = { [weak self] in self?.onFocus?() }
        picture.onZoom = { [weak self] in
            self?.onZoom?()
            self?.drawIfNeeded()
        }
        message.alignment = .center
        message.textColor = .secondaryLabelColor
        message.isHidden = true
        for view in [picture, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            pane.addSubview(view)
        }
        NSLayoutConstraint.activate([
            picture.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            picture.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            picture.topAnchor.constraint(equalTo: pane.topAnchor),
            picture.bottomAnchor.constraint(equalTo: pane.bottomAnchor),
            message.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: 12),
            message.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -12),
            message.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -12),
        ])
        drawIfNeeded()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// Shows the drawing with the code to its left, or by itself.
    func arrange(beside editor: EditorView?) {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let editor {
            addArrangedSubview(editor)
        }
        addArrangedSubview(pane)
        adjustSubviews()
        if editor != nil {
            setPosition(bounds.width / 2, ofDividerAt: 0)
        }
    }

    // MARK: Drawing

    /// Draws again when the text or the size on screen isn't what was drawn. One drawing goes on at a time, and what
    /// changes meanwhile is in the next.
    func drawIfNeeded() {
        // Half a file isn't a drawing.
        guard file.isReady else {
            return
        }
        let text = file.document.currentText()
        let scale = (window?.backingScaleFactor ?? 2) * max(picture.magnification, 1)
        let isTextNew = drawnText.map { !$0.isSameTree(text) } ?? true
        guard !isDrawing, !isStuck, isTextNew || scale > drawnScale * 1.01 else {
            return
        }
        isDrawing = true
        drawnText = text
        drawnScale = scale
        Task { [weak self] in
            let outcome = await SVGDrawing.draw(DocumentText(text), scale: scale)
            self?.take(outcome)
        }
    }

    private func take(_ outcome: SVGDrawing.Outcome) {
        isDrawing = false
        switch outcome {
        case let .drawn(drawn):
            size = drawn.size
            let image = NSImage(cgImage: drawn.image, size: drawn.size)
            picture.show(Picture.Shown(image: image, size: drawn.size, isDrawing: true))
            say(nil)
        case .unreadable:
            // The last drawing stays, since the text is this way at every other key.
            say(String(localized: "This isn’t an SVG that can be drawn right now."))
        case .tooLarge:
            say(String(localized: "This SVG is too large to preview."))
        case .tooSlow:
            isStuck = true
            say(String(localized: "This SVG takes too long to draw. Open its tab again to retry."))
        }
        onZoom?()
        drawIfNeeded()
    }

    private func say(_ text: String?) {
        message.stringValue = text ?? ""
        message.isHidden = text == nil
    }
}

/// Keeps both sides wide enough to see.
private final class PreviewLimits: NSObject, NSSplitViewDelegate {
    private static let smallestSide: CGFloat = 120

    func splitView(
        _ view: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt _: Int
    ) -> CGFloat {
        max(proposed, min(Self.smallestSide, view.bounds.width / 2))
    }

    func splitView(
        _ view: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt _: Int
    ) -> CGFloat {
        min(proposed, max(view.bounds.width - Self.smallestSide, view.bounds.width / 2))
    }
}
#endif
