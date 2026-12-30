#if os(macOS)
import AppKit
import PDFKit

/// Shows a PDF in a tab, for reading only.
final class PDFTabView: NSView, ZoomableView {
    private static let step: CGFloat = 1.25
    /// The most that fitting the width enlarges a page. In a wide window, its text would be huge.
    private static let largestFit: CGFloat = 1.5

    var onFocus: (() -> Void)? {
        didSet { pages.onFocus = onFocus }
    }

    var onZoom: (() -> Void)?
    /// Called when another page is in view.
    var onMove: (() -> Void)?
    let pages = ReadOnlyPDFView()
    private(set) lazy var finding = PDFFinding(in: self)
    private var shown: PDFFile
    private var isFitting = true
    private var hasBeenPlaced = false
    private var observing: [Task<Void, Never>] = []

    init(_ file: PDFFile) {
        shown = file
        super.init(frame: .zero)
        pages.document = file.makeDocument()
        pages.displaysPageBreaks = true
        pages.backgroundColor = .underPageBackgroundColor
        addSubview(pages)
        observing = [
            observe(.PDFViewPageChanged) { $0.onMove?() },
            observe(.PDFViewScaleChanged) { $0.scaleChanged() },
            observe(.PDFViewVisiblePagesChanged) { $0.pages.lockForms() },
        ]
        pages.lockForms()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    isolated deinit {
        observing.forEach { $0.cancel() }
    }

    private func observe(_ name: Notification.Name, _ act: @escaping (PDFTabView) -> Void) -> Task<Void, Never> {
        Task { [weak self, weak pages] in
            for await _ in NotificationCenter.default.notifications(named: name, object: pages).map(\.name) {
                guard let self else {
                    return
                }
                act(self)
            }
        }
    }

    override var isFlipped: Bool {
        true
    }

    override func layout() {
        super.layout()
        let top = finding.bar?.height ?? 0
        finding.bar?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: top)
        pages.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(bounds.height - top, 0))
        fit()
    }

    /// Shows the file as it is now, at the page and the size it was.
    func show(_ file: PDFFile) {
        guard file !== shown else {
            return
        }
        shown = file
        let page = pageIndex, scale = pages.scaleFactor
        finding.close()
        pages.document = file.makeDocument()
        pages.scaleFactor = scale
        fit()
        if let document = pages.document, let old = document.page(at: min(page, document.pageCount - 1)) {
            pages.go(to: top(of: old))
        }
        pages.lockForms()
        onMove?()
    }

    private var pageIndex: Int {
        guard let document = pages.document, let page = pages.currentPage else {
            return 0
        }
        return max(document.index(for: page), 0)
    }

    /// The page in view, of how many. Nil while it still needs its password.
    var place: String? {
        guard let document = pages.document, !document.isLocked else {
            return nil
        }
        return String(localized: "Page \(pageIndex + 1) of \(document.pageCount)")
    }

    var bytes: Int {
        shown.data.count
    }

    // MARK: Zooming

    var percent: Int {
        Int((pages.scaleFactor * 100).rounded())
    }

    func zoom(isIn: Bool) {
        zoom(to: pages.scaleFactor * (isIn ? Self.step : 1 / Self.step))
    }

    func showActualSize() {
        zoom(to: 1)
    }

    func zoomToFit() {
        isFitting = true
        fit()
        onZoom?()
    }

    private var fittingScale: CGFloat {
        min(pages.scaleFactorForSizeToFit, Self.largestFit)
    }

    private func fit() {
        guard isFitting, pages.frame.width > 0, fittingScale > 0, pages.scaleFactor != fittingScale else {
            return
        }
        // Scaling keeps what's in the middle where it is, and not what's at the top.
        let place = hasBeenPlaced ? pages.currentDestination : pages.document?.page(at: 0).map(top)
        pages.scaleFactor = fittingScale
        if let place {
            pages.go(to: place)
        }
        hasBeenPlaced = true
    }

    private func top(of page: PDFPage) -> PDFDestination {
        PDFDestination(page: page, at: NSPoint(x: 0, y: page.bounds(for: pages.displayBox).maxY))
    }

    /// A pinch, or the pages' own menu, can have changed it.
    private func scaleChanged() {
        isFitting = isFitting && abs(pages.scaleFactor - fittingScale) < 0.001
        onZoom?()
    }

    private func zoom(to scale: CGFloat) {
        isFitting = false
        pages.scaleFactor = min(max(scale, pages.minScaleFactor), pages.maxScaleFactor)
        onZoom?()
    }
}

/// The pages, whose forms can't be filled in.
final class ReadOnlyPDFView: PDFView {
    // PDFKit never returns when a view is its own delegate.
    private let links = PDFLinks()
    var onFocus: (() -> Void)?

    init() {
        super.init(frame: .zero)
        delegate = links
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override func becomeFirstResponder() -> Bool {
        onFocus?()
        return super.becomeFirstResponder()
    }

    override func mouseDown(with event: NSEvent) {
        onFocus?()
        super.mouseDown(with: event)
    }

    /// Keeps the fields of the pages in view from being filled in, which would never be saved.
    func lockForms() {
        for page in visiblePages {
            for field in page.annotations where field.widgetFieldType != PDFAnnotationWidgetSubtype(rawValue: "") {
                field.isReadOnly = true
            }
        }
    }
}

/// What a click on a link does. Nothing in the file runs, since PDFKit has no scripts, and it opens nothing by itself.
final class PDFLinks: NSObject, PDFViewDelegate {
    private static let webSchemes: Set<String> = ["http", "https"]

    /// Whether a link leads to a page that a browser shows. Any other could open an app, or a file.
    static func isWebPage(_ url: URL) -> Bool {
        url.scheme.map { webSchemes.contains($0.lowercased()) } == true && url.host()?.isEmpty == false
    }

    func pdfViewWillClick(onLink view: PDFView, with url: URL) {
        guard let window = view.window else {
            return
        }
        let alert = NSAlert()
        guard Self.isWebPage(url) else {
            alert.messageText = String(localized: "This link isn’t to a web page, so Transom doesn’t open it")
            alert.informativeText = url.absoluteString
            alert.beginSheetModal(for: window)
            return
        }
        alert.messageText = String(localized: "Do you want to open this link in your browser?")
        alert.informativeText = url.absoluteString
        alert.addButton(withTitle: String(localized: "Open"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.beginSheetModal(for: window) { answer in
            if answer == .alertFirstButtonReturn {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// A link to another PDF, which can be anywhere on the disk.
    func pdfViewOpenPDF(_: PDFView, forRemoteGoToAction _: PDFActionRemoteGoTo) {
        NSSound.beep()
    }
}
#endif
