#if os(macOS)
import AppKit
import TransomKit

/// How far a file has come that takes a while to open, with a button that gives up on it.
final class LoadingProgress: NSStackView {
    var onStop: (() -> Void)?
    private let label = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let stop = NSButton()

    init() {
        super.init(frame: .zero)
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        label.textColor = .secondaryLabelColor
        bar.style = .bar
        bar.controlSize = .small
        bar.setAccessibilityLabel(String(localized: "Loading"))
        stop.isBordered = false
        stop.refusesFirstResponder = true
        stop.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)
        stop.contentTintColor = .secondaryLabelColor
        stop.toolTip = String(localized: "Stop opening this file, and close its tab")
        stop.setAccessibilityLabel(String(localized: "Stop opening this file"))
        stop.target = self
        stop.action = #selector(stopClicked)
        spacing = 6
        setViews([label, bar, stop], in: .leading)
        bar.widthAnchor.constraint(equalToConstant: 100).isActive = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// Shows nothing for a file that's open, or that's about to be.
    func show(_ file: OpenFile?) {
        guard let file, !file.isReady, file.refusal == nil, file.isSlow else {
            isHidden = true
            bar.stopAnimation(nil)
            return
        }
        if let percent = file.status.progress {
            label.stringValue = String(localized: "Loading \(percent)%")
            bar.stopAnimation(nil)
            bar.isIndeterminate = false
            bar.doubleValue = Double(percent)
        } else {
            label.stringValue = String(localized: "Opening")
            bar.isIndeterminate = true
            bar.startAnimation(nil)
        }
        isHidden = false
    }

    @objc private func stopClicked() {
        onStop?()
    }
}
#endif
