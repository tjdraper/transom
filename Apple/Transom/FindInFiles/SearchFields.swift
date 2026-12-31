#if os(macOS)
import AppKit

/// What to look for in a project's files, and what to put in its place.
final class SearchFields: NSView {
    private static let rowHeight: CGFloat = 32
    private static let margin: CGFloat = 4

    /// Called once something is typed. `isReplacement` is for the text to put in.
    var onType: (() -> Void)?
    /// Called for Return, and for Shift-Return when it's backward.
    var onReturn: ((_ isBackward: Bool) -> Void)?
    /// Called to go on to the results.
    var onDown: (() -> Void)?
    /// Called for Escape and the Done button.
    var onClose: (() -> Void)?
    /// Called before a button's command is run.
    var onButton: (() -> Void)?

    private let find = NSSearchField()
    private let replacement = NSTextField()
    private let included = NSTextField()
    private let excluded = NSTextField()
    private let result = NSTextField(labelWithString: "")
    private var toggles: [LastSearch.Option: CommandButton] = [:]
    private lazy var replaceButton = CommandButton(
        "replaceChosen", title: String(localized: "Replace")
    ) { [weak self] in self?.onButton?() }
    private var rows: [NSStackView] = []

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        prepareFields()
        fillRows()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var isFlipped: Bool {
        true
    }

    private var isReplacing = false {
        didSet { rows[1].isHidden = !isReplacing }
    }

    var height: CGFloat {
        Self.rowHeight * CGFloat(isReplacing ? 3 : 2) + Self.margin
    }

    override func layout() {
        super.layout()
        var top: CGFloat = 0
        for row in rows where !row.isHidden {
            row.frame = NSRect(x: 0, y: top, width: bounds.width, height: Self.rowHeight)
            top += Self.rowHeight
        }
    }

    // MARK: What it's made of

    private func prepareFields() {
        let named = [
            (find, String(localized: "Find in Files")), (replacement, String(localized: "Replace")),
            (included, String(localized: "Only in, such as *.php, src/")),
            (excluded, String(localized: "Not in, such as tests/, *.min.js")),
        ]
        for (field, name) in named {
            field.delegate = self
            field.placeholderString = name
            field.setAccessibilityLabel(name)
            field.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .regular)
            field.isAutomaticTextCompletionEnabled = false
            field.lineBreakMode = .byClipping
            field.cell?.isScrollable = true
            field.setContentHuggingPriority(.init(1), for: .horizontal)
            field.setContentCompressionResistancePriority(.init(2), for: .horizontal)
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 90).isActive = true
        }
        for field in [replacement, included, excluded] {
            field.bezelStyle = .roundedBezel
        }
        result.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        result.lineBreakMode = .byTruncatingTail
        result.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func fillRows() {
        let prepare: () -> Void = { [weak self] in
            self?.onButton?()
        }
        for option in SearchSettings.options {
            toggles[option] = option.button(prepare: prepare)
        }
        let previous = CommandButton("previousResult", symbol: "chevron.up", prepare: prepare)
        let next = CommandButton("nextResult", symbol: "chevron.down", prepare: prepare)
        let close = NSButton(title: String(localized: "Done"), target: self, action: #selector(closeClicked))
        close.bezelStyle = .push
        let options = SearchSettings.options.compactMap { toggles[$0] }
        // The count is before the buttons, so that they stay where they are as it changes.
        let findRow = row([find, result] + options + [previous, next, close])
        // What there isn't room for goes first, and all of it is in the menus too.
        for option in options {
            findRow.setVisibilityPriority(.init(300), for: option)
        }
        findRow.setVisibilityPriority(.init(400), for: previous)
        findRow.setVisibilityPriority(.init(400), for: next)
        rows = [findRow, row([replacement, replaceButton]), row([included, excluded])]
        included.widthAnchor.constraint(equalTo: excluded.widthAnchor).isActive = true
        isReplacing = false
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let row = NSStackView()
        row.setViews(views, in: .leading)
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        row.distribution = .fill
        row.setClippingResistancePriority(.init(1), for: .horizontal)
        addSubview(row)
        return row
    }

    @objc private func closeClicked() {
        onClose?()
    }

    /// Tab goes around them, and then to the results.
    private func connectKeys() {
        let fields = isReplacing ? [find, replacement, included, excluded] : [find, included, excluded]
        for (field, next) in zip(fields, fields.dropFirst() + [fields[0]]) {
            field.nextKeyView = next
        }
    }

    // MARK: What it shows

    func show(_ settings: SearchSettings) {
        let texts = [
            (find, settings.text), (replacement, settings.replacement), (included, settings.included),
            (excluded, settings.excluded),
        ]
        for (field, text) in texts where field.stringValue != text {
            field.stringValue = text
        }
        for (option, toggle) in toggles {
            toggle.state = settings.options.contains(option) ? .on : .off
        }
        if isReplacing != settings.isReplacing {
            isReplacing = settings.isReplacing
            needsLayout = true
        }
        connectKeys()
    }

    /// Puts what's typed into the settings.
    func fill(_ settings: inout SearchSettings) {
        settings.text = find.stringValue
        settings.replacement = replacement.stringValue
        settings.included = included.stringValue
        settings.excluded = excluded.stringValue
    }

    func showResult(_ text: String, isProblem: Bool) {
        guard result.stringValue != text else {
            return
        }
        result.stringValue = text
        result.toolTip = text
        result.textColor = isProblem ? .systemRed : .secondaryLabelColor
        NSAccessibility.post(
            element: self, notification: .announcementRequested, userInfo: [.announcement: text]
        )
    }

    /// Says how many it would replace, before it's pressed.
    func showReplacing(_ title: String, isPossible: Bool) {
        replaceButton.title = title
        replaceButton.isEnabled = isPossible
    }

    /// Puts the keyboard in a field, with what's in it ready to be typed over.
    func focus(onReplacement: Bool) {
        (onReplacement && isReplacing ? replacement : find).selectText(nil)
    }
}

extension SearchFields: NSSearchFieldDelegate {
    func controlTextDidChange(_: Notification) {
        onType?()
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            onReturn?(NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
        case #selector(NSResponder.moveDown(_:)):
            onDown?()
        default:
            return false
        }
        return true
    }
}
#endif
