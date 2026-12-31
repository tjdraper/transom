#if os(macOS)
import AppKit

/// What a part says when it has no text to show.
final class EditorNotice: NSView {
    var onTryAgain: (() -> Void)?
    private let message = NSTextField(wrappingLabelWithString: "")
    private let tryAgain = NSButton(title: String(localized: "Try Again"), target: nil, action: nil)
    private let openElsewhere = NSButton(
        title: "", target: nil, action: #selector(EditorWindowController.openElsewhere(_:))
    )

    init() {
        super.init(frame: .zero)
        message.alignment = .center
        message.textColor = .secondaryLabelColor
        message.font = .preferredFont(forTextStyle: .title3)
        tryAgain.target = self
        tryAgain.action = #selector(tryAgainClicked)
        let stack = NSStackView(views: [message, tryAgain, openElsewhere])
        stack.orientation = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let width = stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40)
        // A part can be made before it has any width.
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            width,
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// `opening` is what the button that opens it in another app says.
    func show(_ text: String, canTryAgain: Bool, opening: String? = nil) {
        message.stringValue = text
        tryAgain.isHidden = !canTryAgain
        openElsewhere.isHidden = opening == nil
        openElsewhere.title = opening ?? ""
    }

    /// For a file that isn't text, until there's something to show.
    func show(_ picture: Picture, of tab: FileTab) {
        switch picture.state {
        case .loading, .shown, .pdf:
            show("", canTryAgain: false)
        case .notShowable:
            let elsewhere = OpeningElsewhere(of: tab.path, in: tab.workspace)
            show(elsewhere.explanation, canTryAgain: false, opening: elsewhere.title)
        case let .failed(text):
            show(text, canTryAgain: true)
        }
    }

    @objc private func tryAgainClicked() {
        onTryAgain?()
    }
}
#endif
