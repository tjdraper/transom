#if os(macOS)
import AppKit

/// What the find bar and the commands about finding work on: an editor, or a PDF.
protocol Finding: AnyObject {
    var bar: FindBar? { get }
    /// Whether what's selected can be looked for.
    var canUseSelection: Bool { get }
    func open(replacing: Bool)
    func close()
    func setText(_ text: String)
    func toggle(_ option: LastSearch.Option)
    func isOn(_ option: LastSearch.Option) -> Bool
    func goToNext(isBackward: Bool)
    /// False when nothing that can be looked for is selected.
    @discardableResult
    func useSelection() -> Bool
    func replaceNext()
    /// Makes the commands, which go to the part being used, come to this one.
    func becomeActive()
}

/// The bar above an editor's text for finding and replacing in it, or above a PDF for finding.
final class FindBar: NSView {
    private static let rowHeight: CGFloat = 34

    private unowned let finding: any Finding
    private let options: [LastSearch.Option]
    private let field = NSSearchField()
    private let replacement = NSTextField()
    private let result = NSTextField(labelWithString: "")
    private var toggles: [LastSearch.Option: NSButton] = [:]
    private let findRow = NSStackView()
    private let replaceRow = NSStackView()

    /// `options` are those there are buttons for.
    init(finding: any Finding, options: [LastSearch.Option] = LastSearch.Option.allCases) {
        self.finding = finding
        self.options = options
        super.init(frame: .zero)
        wantsLayer = true
        // The strip above the text cuts off what doesn't fit in a narrow part.
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Find"))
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

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    var showsReplacement = false {
        didSet { replaceRow.isHidden = !showsReplacement }
    }

    var height: CGFloat {
        showsReplacement ? Self.rowHeight * 2 - 4 : Self.rowHeight
    }

    override func layout() {
        super.layout()
        findRow.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.rowHeight)
        replaceRow.frame = NSRect(x: 0, y: Self.rowHeight - 4, width: bounds.width, height: Self.rowHeight)
    }

    // MARK: What it's made of

    private func prepareFields() {
        for field in [field, replacement] {
            field.delegate = self
            field.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .regular)
            field.controlSize = .regular
            field.isAutomaticTextCompletionEnabled = false
            field.lineBreakMode = .byClipping
            field.cell?.isScrollable = true
            field.setContentHuggingPriority(.init(1), for: .horizontal)
            field.setContentCompressionResistancePriority(.init(2), for: .horizontal)
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 90).isActive = true
        }
        // Tab goes between the two, whatever macOS's setting for the other controls is.
        field.nextKeyView = replacement
        replacement.nextKeyView = field
        replacement.bezelStyle = .roundedBezel
        field.placeholderString = String(localized: "Find")
        replacement.placeholderString = String(localized: "Replace")
        field.setAccessibilityLabel(String(localized: "Find"))
        replacement.setAccessibilityLabel(String(localized: "Replace with"))
        result.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        result.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
    }

    private func fillRows() {
        let all: [LastSearch.Option] = [.matchCase, .wholeWords, .regex, .selection]
        let options = all.filter(self.options.contains)
        let prepare: () -> Void = { [weak self] in
            self?.finding.becomeActive()
        }
        for option in options {
            toggles[option] = option.button(prepare: prepare)
        }
        let previous = CommandButton("findPrevious", symbol: "chevron.up", prepare: prepare)
        let next = CommandButton("findNext", symbol: "chevron.down", prepare: prepare)
        let close = NSButton(title: String(localized: "Done"), target: self, action: #selector(closeClicked))
        close.bezelStyle = .push
        fill(findRow, with: [field] + options.compactMap { toggles[$0] } + [result, previous, next, close])
        // What there isn't room for goes first, and all of it is in the menu too.
        for option in options {
            if let toggle = toggles[option] {
                findRow.setVisibilityPriority(.init(300), for: toggle)
            }
        }
        findRow.setVisibilityPriority(.init(200), for: result)
        findRow.setVisibilityPriority(.init(400), for: previous)
        findRow.setVisibilityPriority(.init(400), for: next)

        let replaceAll = CommandButton("replaceAll", title: String(localized: "Replace All"), prepare: prepare)
        let selectAll = CommandButton("selectMatches", title: String(localized: "Select All"), prepare: prepare)
        fill(replaceRow, with: [
            replacement, CommandButton("replaceNext", title: String(localized: "Replace"), prepare: prepare),
            replaceAll, selectAll,
        ])
        replaceRow.setVisibilityPriority(.init(300), for: selectAll)
        replaceRow.setVisibilityPriority(.init(400), for: replaceAll)
        replaceRow.isHidden = true
    }

    private func fill(_ row: NSStackView, with views: [NSView]) {
        row.setViews(views, in: .leading)
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        row.distribution = .fill
        row.setClippingResistancePriority(.init(1), for: .horizontal)
        addSubview(row)
    }

    @objc private func closeClicked() {
        finding.close()
    }

    // MARK: What it shows

    func show(_ search: LastSearch, isInSelection: Bool) {
        if field.stringValue != search.text {
            field.stringValue = search.text
        }
        if replacement.stringValue != search.replacement {
            replacement.stringValue = search.replacement
        }
        for (option, toggle) in toggles {
            let isOn = option == .selection ? isInSelection : search.options.contains(option)
            toggle.state = isOn ? .on : .off
        }
    }

    func showResult(_ text: String, isProblem: Bool = false, details: String? = nil) {
        guard result.stringValue != text || result.toolTip != details else {
            return
        }
        result.stringValue = text
        result.toolTip = details
        result.textColor = isProblem ? .systemRed : .secondaryLabelColor
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: [text, details].compactMap(\.self).joined(separator: ", ")]
        )
    }

    /// Puts the keyboard in a field, with what's in it ready to be typed over.
    func focus(onReplacement: Bool) {
        (onReplacement && showsReplacement ? replacement : field).selectText(nil)
    }
}

extension FindBar: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        if notification.object as? NSTextField === replacement {
            LastSearch.shared.replacement = replacement.stringValue
        } else {
            finding.setText(field.stringValue)
        }
    }

    func controlTextDidBeginEditing(_: Notification) {
        finding.becomeActive()
    }

    func control(_ control: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if control === replacement {
                finding.replaceNext()
            } else {
                finding.goToNext(isBackward: NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
            }
        case #selector(NSResponder.cancelOperation(_:)):
            finding.close()
        default:
            return false
        }
        return true
    }
}
#endif
