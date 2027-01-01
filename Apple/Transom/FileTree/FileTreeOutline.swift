#if os(macOS)
import AppKit

/// Adds the keys and the clicks an outline view leaves out.
final class FileTreeOutline: NSOutlineView {
    private var pane: FileTreePane? {
        delegate as? FileTreePane
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if modifiers.isEmpty, event.specialKey == .carriageReturn || event.specialKey == .enter {
            pane?.openSelected()
        } else if Settings.shared.shortcuts.shortcut(pressed: event) == nil
            || NSApp.mainMenu?.performKeyEquivalent(with: event) != true {
            super.keyDown(with: event)
        }
    }

    override func becomeFirstResponder() -> Bool {
        MainMenu.showShortcuts(in: .tree)
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        MainMenu.focusLeft()
        return super.resignFirstResponder()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        // A command from the menu goes to whatever has the keyboard, which has to be the tree.
        window?.makeFirstResponder(self)
        return menu
    }
}

/// A file's icon and name, with a dot after it when it differs from the last commit.
final class FileTreeCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("FileTreeCell")

    private let dot = GitMarkDot()
    /// The name has the whole row without a dot, and while it's being typed.
    private var withoutDot: [NSLayoutConstraint] = []
    private var withDot: [NSLayoutConstraint] = []

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        let icon = NSImageView()
        let name = NSTextField(labelWithString: "")
        name.lineBreakMode = .byTruncatingMiddle
        name.cell?.usesSingleLineMode = true
        name.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [icon, name, dot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        imageView = icon
        textField = name
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5),
            name.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: GitMarkDot.size),
            dot.heightAnchor.constraint(equalToConstant: GitMarkDot.size),
        ])
        withoutDot = [name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2)]
        withDot = [
            dot.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 4),
            dot.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
        ]
        showDot()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private var isDimmed = false

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            showColor()
            dot.isOnSelection = backgroundStyle == .emphasized
        }
    }

    /// Whether its name is being typed, in a field that covers the row's own background.
    var isRenaming = false {
        didSet {
            textField?.isEditable = isRenaming
            showColor()
            showDot()
        }
    }

    private func showColor() {
        if isRenaming {
            textField?.textColor = .textColor
            textField?.backgroundColor = .textBackgroundColor
        } else if backgroundStyle == .emphasized {
            textField?.textColor = .alternateSelectedControlTextColor
        } else {
            textField?.textColor = isDimmed ? .tertiaryLabelColor : .labelColor
        }
    }

    private func showDot() {
        let isShown = dot.mark != nil && !isRenaming
        dot.isHidden = !isShown
        NSLayoutConstraint.deactivate(isShown ? withoutDot : withDot)
        NSLayoutConstraint.activate(isShown ? withDot : withoutDot)
    }

    func showMark(of item: TreeItem) {
        dot.mark = item.mark
        dot.toolTip = item.markDescription
        showDot()
        let parts = [item.name, item.isIgnored ? String(localized: "ignored by Git") : nil, item.markDescription]
        textField?.setAccessibilityLabel(parts.compactMap(\.self).joined(separator: ", "))
    }

    func show(_ item: TreeItem) {
        isDimmed = item.isIgnored || !item.isUsable
        isRenaming = false
        textField?.stringValue = item.name
        imageView?.image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)
        imageView?.alphaValue = isDimmed ? 0.5 : 1
        toolTip = item.isUsable
            ? (item.isLink ? String(localized: "A link") : nil) : String(localized: "Transom can’t open this.")
        showMark(of: item)
    }
}

/// The dot of a file that differs from the last commit.
private final class GitMarkDot: NSView {
    /// This leaves room for the ring.
    static let size: CGFloat = 10

    var mark: GitMark? {
        didSet { needsDisplay = true }
    }

    /// A selected row can have the dot's own color, so there it has a ring.
    var isOnSelection = false {
        didSet { needsDisplay = true }
    }

    override func draw(_: NSRect) {
        guard let mark else {
            return
        }
        if isOnSelection {
            NSColor.alternateSelectedControlTextColor.setFill()
            NSBezierPath(ovalIn: bounds).fill()
        }
        (mark == .changed ? NSColor.systemBlue : .systemGreen).setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5)).fill()
    }
}

extension TreeItem {
    var markDescription: String? {
        switch (mark, isFolder) {
        case (.changed, true): String(localized: "has changed files")
        case (.changed, false): String(localized: "changed since the last commit")
        case (.new, true): String(localized: "has new files")
        case (.new, false): String(localized: "new to Git")
        case (nil, _): nil
        }
    }

    /// The system symbol for what it is.
    var symbol: String {
        isFolder ? "folder" : FileSymbol.name(for: name)
    }
}

/// The system symbol for a kind of file.
enum FileSymbol {
    static func name(for path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "gif", "svg", "webp", "heic", "icns", "ico": "photo"
        case "zip", "gz", "tar", "tgz", "xz": "doc.zipper"
        case "md", "txt", "log": "doc.text"
        default: "doc"
        }
    }
}
#endif
