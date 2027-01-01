#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore
import TransomKit

/// What a tab's file looks like, beside its code or in place of it. It follows what's typed, saved or not.
class FilePreview: NSSplitView {
    /// Called when it gets the keyboard.
    var onFocus: (() -> Void)?
    /// Called when it's zoomed, or something else that the status bar says of it changes.
    var onZoom: (() -> Void)?
    let file: OpenFile
    /// The side with the preview.
    let pane = NSView()
    private(set) weak var editor: EditorView?
    // AppKit never returns when a split view is its own delegate.
    private let limits = PreviewLimits()
    private let message = NSTextField(wrappingLabelWithString: "")

    init(of file: OpenFile, showing content: NSView) {
        self.file = file
        super.init(frame: .zero)
        isVertical = true
        dividerStyle = .thin
        delegate = limits
        message.alignment = .center
        message.textColor = .secondaryLabelColor
        message.isHidden = true
        for view in [content, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            pane.addSubview(view)
        }
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            content.topAnchor.constraint(equalTo: pane.topAnchor),
            content.bottomAnchor.constraint(equalTo: pane.bottomAnchor),
            message.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: 12),
            message.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -12),
            message.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -12),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// Shows the preview with the code to its left, or by itself.
    func arrange(beside editor: EditorView?) {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        self.editor = editor
        if let editor {
            addArrangedSubview(editor)
        }
        addArrangedSubview(pane)
        adjustSubviews()
        if editor != nil {
            setPosition(bounds.width / 2, ofDividerAt: 0)
        }
    }

    /// Says something below the preview, or stops.
    func say(_ text: String?) {
        message.stringValue = text ?? ""
        message.isHidden = text == nil
    }

    /// Whether the keyboard is in the preview, and not in the code beside it.
    var isInUse: Bool {
        (window?.firstResponder as? NSView)?.isDescendant(of: pane) == true
    }

    // MARK: What each kind of file has its own of

    /// What takes the keyboard.
    var keyView: NSView {
        pane
    }

    var zoomable: (any ZoomableView)? {
        nil
    }

    var finding: (any Finding)? {
        nil
    }

    /// Its size in points, for one that has any.
    var size: NSSize? {
        nil
    }

    /// Shows the text as it is now, when that isn't what's shown already.
    func update() {
        // Each kind draws its own.
    }

    /// The cursor or the scroll position of the code may have moved.
    func codeMoved() {
        // Only some kinds follow it.
    }

    /// Its tab or its window came to the front again.
    func cameBack() {
        // Only some kinds show more than their file's own text.
    }

    /// The settings for how files look have changed.
    func displayChanged() {
        // Only some kinds go by them.
    }
}

extension FilePreview {
    /// Whether there's a preview of a file with this name.
    static func isPossible(_ path: String) -> Bool {
        isDrawing(path) || isMarkdown(path)
    }

    static func make(for tab: FileTab, _ file: OpenFile) -> FilePreview {
        guard !isDrawing(file.path) else {
            return SVGPreview(of: file)
        }
        return MarkdownFilePreview(of: file, in: tab, editingWith: tab.previewMode == .editing ? tab.editor : nil)
    }

    static func modes(for path: String) -> [PreviewMode] {
        guard isPossible(path) else {
            return []
        }
        return isDrawing(path) ? [.code, .both, .preview] : PreviewMode.allCases
    }

    /// What a file is shown as when it's opened, and nobody has chosen anything else for it.
    static func firstMode(for path: String) -> PreviewMode {
        isPossible(path) && !isDrawing(path) ? Settings.shared.display.preview.opensAs : .code
    }

    private static func isDrawing(_ path: String) -> Bool {
        path.lowercased().hasSuffix(".svg")
    }

    private static func isMarkdown(_ path: String) -> Bool {
        transom.Language.ofFile(std.string(path.lastPathComponent), std.string("")).id() == std.string("markdown")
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
