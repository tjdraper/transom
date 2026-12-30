#if os(macOS)
import AppKit
import TransomKit

/// Over an editor whose file was changed or deleted by something else, when there's a choice to make about it.
final class FileChangeBar: NSView {
    static let height: CGFloat = 34

    private enum Notice: Equatable {
        case deleted
        case conflict(ConflictNames)
        case comparing(ConflictNames, chosen: Int, count: Int)
    }

    weak var part: EditorPart?
    private var notice: Notice?
    private let icon = NSImageView()
    private let message = NSTextField(labelWithString: "")
    private let row = NSStackView()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        icon.contentTintColor = .systemOrange
        message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        message.lineBreakMode = .byTruncatingTail
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)
        row.setClippingResistancePriority(.init(1), for: .horizontal)
        row.autoresizingMask = [.width, .height]
        addSubview(row)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "This file was changed elsewhere"))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    var isNeeded: Bool {
        notice != nil
    }

    /// Shows what there is to say about a tab's file, if anything.
    func show(_ tab: FileTab?) {
        let new = tab.flatMap(Self.notice(for:))
        guard new != notice else {
            return
        }
        let wasNeeded = isNeeded
        notice = new
        fill()
        if isNeeded, !wasNeeded, window != nil {
            NSAccessibility.post(
                element: self, notification: .announcementRequested, userInfo: [.announcement: message.stringValue]
            )
        }
    }

    private static func notice(for tab: FileTab) -> Notice? {
        guard let file = tab.file, file.isReady else {
            return nil
        }
        if let settling = file.settling {
            let names = ConflictNames(settling)
            guard let comparison = tab.comparison else {
                return .conflict(names)
            }
            let versions = comparison.versions
            return .comparing(names, chosen: versions?.chosenCount ?? 0, count: versions?.changes.count ?? 0)
        }
        return file.isDeleted ? .deleted : nil
    }

    private func fill() {
        row.views.forEach(row.removeView)
        var buttons: [NSButton] = []
        var symbol = "exclamationmark.triangle.fill"
        switch notice {
        case .deleted:
            symbol = "trash"
            message.stringValue = String(localized: "This file was deleted. Its text is still here until you close it.")
            buttons = [button("save", String(localized: "Save Again"))]
        case let .conflict(names):
            message.stringValue = names.explanation
            buttons = [
                button("compareVersions", String(localized: "Compare")), button("keepMine", names.keepMine),
                button("useTheirs", names.useTheirs),
            ]
        case let .comparing(names, chosen, count):
            message.stringValue = count == 0
                ? names.explanation : String(localized: "Choose which to keep. \(chosen) of \(count) chosen.")
            let finish = button("finishComparing", String(localized: "Finish"))
            finish.isEnabled = count > 0 && chosen == count
            finish.bezelColor = finish.isEnabled ? .controlAccentColor : nil
            buttons = [
                button("compareVersions", String(localized: "Back to Editor")), button("keepMine", names.keepMine),
                button("useTheirs", names.useTheirs), finish,
            ]
        case nil:
            return
        }
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        message.toolTip = message.stringValue
        row.setViews([icon, message], in: .leading)
        row.setViews(buttons, in: .trailing)
    }

    /// A button that runs one of the commands.
    private func button(_ id: String, _ title: String) -> NSButton {
        let button = NSButton(title: title, target: self, action: #selector(clicked(_:)))
        button.identifier = NSUserInterfaceItemIdentifier(id)
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.bezelStyle = .push
        return button
    }

    @objc private func clicked(_ sender: NSButton) {
        part?.becomeActive()
        if let command = sender.identifier.flatMap({ Command.withID($0.rawValue) }) {
            NSApp.sendAction(command.action, to: nil, from: command.menuItem())
        }
    }

    /// Draws the eye to it, for someone who tried to save before settling what's in it.
    func flash() {
        NSSound.beep()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            return
        }
        let flash = CABasicAnimation(keyPath: "backgroundColor")
        flash.fromValue = NSColor.systemOrange.withAlphaComponent(0.5).cgColor
        flash.duration = 0.6
        layer?.add(flash, forKey: "flash")
    }
}
#endif
