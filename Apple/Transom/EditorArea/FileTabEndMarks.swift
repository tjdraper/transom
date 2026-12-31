#if os(macOS)
import AppKit

/// What's at the right end of a file tab: whether it's pinned, and its shortcut.
final class FileTabEndMarks: NSStackView {
    static let margin: CGFloat = 10
    static let gap: CGFloat = 6

    private let pin = NSImageView(
        image: NSImage(systemSymbolName: "pin.fill", accessibilityDescription: nil) ?? NSImage()
    )
    private let label = NSTextField(labelWithString: "")
    private(set) var shortcut: String?

    init() {
        super.init(frame: .zero)
        pin.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
        pin.contentTintColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 11)
        label.textColor = .tertiaryLabelColor
        spacing = Self.gap
        setViews([pin, label], in: .trailing)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    func show(isPinned: Bool, shortcut: String?) {
        self.shortcut = shortcut
        pin.isHidden = !isPinned
        label.stringValue = shortcut ?? ""
        label.isHidden = shortcut == nil
    }
}
#endif
