#if os(macOS)
import AppKit
import TransomCore

/// Shows what a change's lines were in the last commit, and can put them back.
final class OldLinesPopover: NSPopover {
    private static let widths: ClosedRange<CGFloat> = 340 ... 760
    private static let mostHeight: CGFloat = 320

    let change: transom.LineChange
    private let compared: transom.Rope

    init(_ change: transom.LineChange, in canvas: EditorCanvas) {
        self.change = change
        compared = canvas.document.comparedText()
        super.init()
        behavior = .transient
        animates = false
        let old = OldLines(change, in: compared, language: canvas.document.language())
        let controller = NSViewController()
        controller.view = Self.makeView(change, old, canvas)
        contentViewController = controller
        contentSize = controller.view.fittingSize
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// Whether the change it's about is still the same one.
    func isCurrent(in document: transom.Document) -> Bool {
        let index = document.firstLineChangeReaching(change.lines.first)
        return index < document.lineChangeCount() && document.lineChange(index) == change
            && document.comparedText().isSameTree(compared)
    }

    private static func makeView(
        _ change: transom.LineChange, _ old: OldLines, _ canvas: EditorCanvas
    ) -> NSView {
        let title = NSTextField(labelWithString: change.title)
        title.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        title.textColor = .secondaryLabelColor
        let previous = button("previousChange", symbol: "chevron.up", on: canvas)
        let next = button("nextChange", symbol: "chevron.down", on: canvas)
        let putBack = button("putBackLines", symbol: nil, on: canvas)
        putBack.title = change.kind() == .Added ? String(localized: "Remove") : String(localized: "Put Back")
        putBack.isEnabled = canvas.file.isReady
        let bar = NSStackView()
        bar.setViews([title], in: .leading)
        bar.setViews([previous, next, putBack], in: .trailing)
        bar.spacing = 8
        let stack = NSStackView(views: [bar])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        var width = widths.lowerBound
        if change.kind() != .Added {
            let text = textView(old, canvas.surface)
            width = min(max(text.width, widths.lowerBound), widths.upperBound)
            stack.addArrangedSubview(text.view)
            text.view.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        bar.widthAnchor.constraint(equalToConstant: width).isActive = true
        // A stack's own insets don't count in the size a popover gives it.
        let view = OldLinesContent(canvas)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
        ])
        return view
    }

    /// The command itself, so its shortcut and its name are the list's.
    private static func button(_ id: String, symbol: String?, on canvas: EditorCanvas) -> NSButton {
        let command = Command.withID(id)
        let button = NSButton(title: command?.title ?? "", target: canvas, action: command?.action)
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.toolTip = command?.title
        button.identifier = NSUserInterfaceItemIdentifier(id)
        if let symbol {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: command?.title)
            button.imagePosition = .imageOnly
            button.isBordered = false
        }
        return button
    }

    private static func textView(_ old: OldLines, _ surface: EditorSurface) -> (view: NSView, width: CGFloat) {
        let text = OldLinesTextView(old, surface)
        let size = text.frame.size
        let scroll = NSScrollView()
        scroll.documentView = text
        scroll.hasVerticalScroller = size.height > mostHeight
        scroll.hasHorizontalScroller = size.width > widths.upperBound
        scroll.drawsBackground = true
        scroll.backgroundColor = text.backgroundColor
        scroll.borderType = .lineBorder
        scroll.heightAnchor.constraint(equalToConstant: min(size.height, mostHeight) + 2).isActive = true
        return (scroll, size.width + 2)
    }
}

/// Sends the commands about changes to the editor, since the popover has the keyboard while it's open.
private final class OldLinesContent: NSView {
    private weak var canvas: EditorCanvas?

    init(_ canvas: EditorCanvas) {
        self.canvas = canvas
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        canvas?.canChangeBack(action) == nil ? super.supplementalTarget(forAction: action, sender: sender) : canvas
    }
}

/// The lines themselves, which can be selected and copied.
private final class OldLinesTextView: NSTextView {
    private let old: OldLines

    init(_ old: OldLines, _ surface: EditorSurface) {
        self.old = old
        let layout = NSLayoutManager()
        let storage = NSTextStorage(string: old.string, attributes: [
            .font: surface.font.font as NSFont,
            .foregroundColor: NSColor(cgColor: surface.theme.text) ?? .textColor,
            .paragraphStyle: Self.paragraphs(surface.font),
        ])
        let endless = CGFloat.greatestFiniteMagnitude
        let container = NSTextContainer(size: NSSize(width: endless, height: endless))
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        super.init(frame: .zero, textContainer: container)
        isEditable = false
        isRichText = false
        isHorizontallyResizable = true
        isVerticallyResizable = true
        maxSize = NSSize(width: endless, height: endless)
        textContainerInset = NSSize(width: 4, height: 6)
        backgroundColor = NSColor(cgColor: surface.theme.background) ?? .textBackgroundColor
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).size
        setFrameSize(NSSize(width: ceil(used.width) + 18, height: ceil(used.height) + 12))
        setAccessibilityLabel(String(localized: "Lines from the last commit"))
        old.highlight(storage, theme: surface.theme)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private static func paragraphs(_ font: EditorFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.tabStops = []
        style.defaultTabInterval = font.cellWidth * CGFloat(font.tabColumns)
        style.minimumLineHeight = font.rowHeight
        return style
    }
}

extension transom.LineChange {
    /// What it is, and where, for the popover and for VoiceOver.
    var title: String {
        let first = lines.first.value + 1
        let last = lines.end.value
        let old = before.end.value - before.first.value
        return switch kind() {
        case .Added where first == last: String(localized: "Line \(first) was added")
        case .Added: String(localized: "Lines \(first)–\(last) were added")
        case .Removed where old == 1: String(localized: "1 line was removed")
        case .Removed: String(localized: "\(old) lines were removed")
        case .Modified where first == last: String(localized: "Line \(first) was changed")
        default: String(localized: "Lines \(first)–\(last) were changed")
        }
    }
}
#endif
