#if os(macOS)
import AppKit

extension AppDelegate {
    @objc func toggleDisplay(_ sender: NSMenuItem) {
        if let option = (sender.representedObject as? String).flatMap(DisplaySettings.Option.init) {
            changeDisplay { $0[option].toggle() }
        }
    }

    @objc func showInvisibles(_ sender: NSMenuItem) {
        if let choice = (sender.representedObject as? String).flatMap(DisplaySettings.Invisibles.init) {
            changeDisplay { $0.invisibles = choice }
        }
    }

    func isChosen(_ item: NSMenuItem) -> Bool {
        let display = Settings.shared.display
        guard let value = item.representedObject as? String else {
            return false
        }
        return DisplaySettings.Option(rawValue: value).map { display[$0] } ?? (display.invisibles.rawValue == value)
    }

    private func changeDisplay(_ change: (inout DisplaySettings) -> Void) {
        SettingsAlert.showIfNeeded(for: "settings.json") {
            try Settings.shared.changeDisplay(change)
        }
    }
}
#endif
