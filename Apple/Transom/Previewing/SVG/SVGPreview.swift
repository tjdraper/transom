#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// An SVG's drawing.
final class SVGPreview: FilePreview {
    private let picture = PictureView()
    private var drawnText: transom.Rope?
    private var drawnScale: CGFloat = 0
    private var isDrawing = false
    // Another try would only leave one more behind that never ends.
    private var isStuck = false
    private var drawnSize: NSSize?

    init(of file: OpenFile) {
        super.init(of: file, showing: picture)
        picture.onFocus = { [weak self] in self?.onFocus?() }
        picture.onZoom = { [weak self] in
            self?.onZoom?()
            self?.update()
        }
        update()
    }

    override var keyView: NSView {
        picture
    }

    override var zoomable: (any ZoomableView)? {
        picture
    }

    override var size: NSSize? {
        drawnSize
    }

    // MARK: Drawing

    /// Draws again when the text or the size on screen isn't what was drawn. One drawing goes on at a time, and what
    /// changes meanwhile is in the next.
    override func update() {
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
            drawnSize = drawn.size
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
        update()
    }
}
#endif
