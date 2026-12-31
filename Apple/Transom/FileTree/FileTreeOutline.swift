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

/// A file's icon and name.
final class FileTreeCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("FileTreeCell")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        let icon = NSImageView()
        let name = NSTextField(labelWithString: "")
        name.lineBreakMode = .byTruncatingMiddle
        name.cell?.usesSingleLineMode = true
        for view in [icon, name] {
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
            name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            name.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    private var isDimmed = false

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { showColor() }
    }

    /// Whether its name is being typed, in a field that covers the row's own background.
    var isRenaming = false {
        didSet {
            textField?.isEditable = isRenaming
            showColor()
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

    func show(_ item: TreeItem) {
        isDimmed = item.isIgnored || !item.isUsable
        isRenaming = false
        textField?.stringValue = item.name
        imageView?.image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)
        imageView?.alphaValue = isDimmed ? 0.5 : 1
        toolTip = item.isUsable
            ? (item.isLink ? String(localized: "A link") : nil) : String(localized: "Transom can’t open this.")
        let description = item.isIgnored ? String(localized: "\(item.name), ignored by Git") : item.name
        textField?.setAccessibilityLabel(description)
    }
}

extension TreeItem {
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
