#if os(macOS)
import AppKit

/// The commands that change the font in use, and leave the others in the list as they are.
extension AppDelegate {
    @objc func makeTextLarger(_: Any?) {
        changeFont { $0.changeSize(by: 1) }
    }

    @objc func makeTextSmaller(_: Any?) {
        changeFont { $0.changeSize(by: -1) }
    }

    @objc func addLineSpacing(_: Any?) {
        changeFont { $0.stepLineSpacing(isUp: true) }
    }

    @objc func removeLineSpacing(_: Any?) {
        changeFont { $0.stepLineSpacing(isUp: false) }
    }

    @objc func toggleLigatures(_: Any?) {
        changeFont { $0.hasLigatures.toggle() }
    }

    func validateFontCommand(_ item: NSMenuItem) -> Bool {
        let fonts = Settings.shared.display.fonts
        let choice = fonts.indexInUse.map { fonts.chosen[$0] } ?? fonts.system
        switch item.action {
        case #selector(makeTextLarger(_:)): return choice.size < FontSettings.Choice.sizes.upperBound
        case #selector(makeTextSmaller(_:)): return choice.size > FontSettings.Choice.sizes.lowerBound
        case #selector(addLineSpacing(_:)): return choice.lineSpacing < FontSettings.Choice.lineSpacings.upperBound
        case #selector(removeLineSpacing(_:)): return choice.lineSpacing > FontSettings.Choice.lineSpacings.lowerBound
        default:
            item.state = choice.hasLigatures ? .on : .off
            return true
        }
    }

    private func changeFont(_ change: (inout FontSettings.Choice) -> Void) {
        changeDisplay { $0.fonts.change($0.fonts.indexInUse, change) }
    }
}
#endif
