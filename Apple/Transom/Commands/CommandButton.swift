#if os(macOS)
import AppKit

/// A button that runs one of the commands.
final class CommandButton: NSButton {
    private let command: Command?
    /// Makes sure that the command reaches what the button is part of.
    private let prepare: () -> Void

    init(
        _ id: String, symbol: String? = nil, title: String? = nil, isToggle: Bool = false,
        prepare: @escaping () -> Void
    ) {
        command = Command.withID(id)
        self.prepare = prepare
        super.init(frame: .zero)
        self.title = title ?? ""
        identifier = NSUserInterfaceItemIdentifier(id)
        toolTip = command?.title
        setAccessibilityLabel(command?.title)
        setButtonType(isToggle ? .pushOnPushOff : .momentaryPushIn)
        bezelStyle = isToggle ? .accessoryBar : (symbol == nil ? .push : .accessoryBarAction)
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: command?.title)
            imagePosition = .imageOnly
        }
        target = self
        action = #selector(clicked)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    @objc private func clicked() {
        prepare()
        if let command {
            NSApp.sendAction(command.action, to: nil, from: command.menuItem())
        }
    }
}

/// The buttons for how a search goes, which look the same wherever there's one.
extension LastSearch.Option {
    @MainActor func button(prepare: @escaping () -> Void) -> CommandButton {
        let id = "searchOption.\(rawValue)"
        switch self {
        case .matchCase: return CommandButton(id, symbol: "textformat", isToggle: true, prepare: prepare)
        case .wholeWords:
            return CommandButton(id, symbol: "textformat.abc.dottedunderline", isToggle: true, prepare: prepare)
        // Better known than any symbol for it.
        case .regex: return CommandButton(id, title: ".*", isToggle: true, prepare: prepare)
        case .selection: return CommandButton(id, symbol: "text.redaction", isToggle: true, prepare: prepare)
        case .ignored: return CommandButton(id, symbol: "eye.slash", isToggle: true, prepare: prepare)
        }
    }
}
#endif
