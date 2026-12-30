#if os(macOS)
import AppKit
import TransomKit

/// How far something has come that takes a while, with a button that stops it.
class StoppableProgress: NSStackView {
    var onStop: (() -> Void)?
    private let label = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let stop = NSButton()

    init(barLabel: String, stopLabel: String, stopHelp: String) {
        super.init(frame: .zero)
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        label.textColor = .secondaryLabelColor
        bar.style = .bar
        bar.controlSize = .small
        bar.setAccessibilityLabel(barLabel)
        stop.isBordered = false
        stop.refusesFirstResponder = true
        stop.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)
        stop.contentTintColor = .secondaryLabelColor
        stop.toolTip = stopHelp
        stop.setAccessibilityLabel(stopLabel)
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

    /// Without a percentage, the bar only says that it's going on.
    func show(_ text: String, percent: Int?) {
        label.stringValue = text
        if let percent {
            bar.stopAnimation(nil)
            bar.isIndeterminate = false
            bar.doubleValue = Double(percent)
        } else {
            bar.isIndeterminate = true
            bar.startAnimation(nil)
        }
        isHidden = false
    }

    func hide() {
        isHidden = true
        bar.stopAnimation(nil)
    }

    @objc private func stopClicked() {
        onStop?()
    }
}

/// How far a file has come that takes a while to open.
final class LoadingProgress: StoppableProgress {
    init() {
        super.init(
            barLabel: String(localized: "Loading"), stopLabel: String(localized: "Stop opening this file"),
            stopHelp: String(localized: "Stop opening this file, and close its tab")
        )
    }

    /// Shows nothing for a file that's open, or that's about to be.
    func show(_ file: OpenFile?) {
        if let picture = file?.picture {
            if let percent = picture.progress {
                show(String(localized: "Loading \(percent)%"), percent: percent)
            } else {
                hide()
            }
            return
        }
        guard let file, !file.isReady, file.refusal == nil, file.isSlow else {
            hide()
            return
        }
        if let percent = file.status.progress {
            show(String(localized: "Loading \(percent)%"), percent: percent)
        } else {
            show(String(localized: "Opening"), percent: nil)
        }
    }
}

/// How far copying files into or out of the project has come.
final class CopyingProgress: StoppableProgress {
    init() {
        super.init(
            barLabel: String(localized: "Copying"), stopLabel: String(localized: "Stop copying"),
            stopHelp: String(localized: "Stop copying, and keep the files that are done")
        )
    }

    func show(_ progress: CopyProgress?) {
        guard let progress else {
            hide()
            return
        }
        if progress.isPreparing || progress.bytesInAll == 0 {
            show(String(localized: "Copying"), percent: nil)
            return
        }
        let percent = progress.bytes * 100 / progress.bytesInAll
        // The files that are done, and the one that isn't.
        let file = min(progress.files + 1, progress.filesInAll)
        show(
            progress.filesInAll == 1 ? String(localized: "Copying \(percent)%")
                : String(localized: "Copying \(file) of \(progress.filesInAll), \(percent)%"),
            percent: percent
        )
    }
}
#endif
