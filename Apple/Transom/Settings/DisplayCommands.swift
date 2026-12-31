#if os(macOS)
import AppKit

extension AppDelegate {
    @objc func toggleDisplay(_ sender: NSMenuItem) {
        if let option = (sender.representedObject as? String).flatMap(DisplaySettings.Option.init) {
            changeDisplay { $0[option].toggle() }
        }
    }

    /// Shows where the settings, themes, and font files are, with a folder ready for each kind.
    @objc func showSettingsFolder(_: Any?) {
        let folder = Settings.shared.folder.url
        do {
            for name in SettingsFolder.foldersOfFiles where Settings.shared.found.problem == nil {
                try FileManager.default.createDirectory(
                    at: folder.appending(path: name), withIntermediateDirectories: true
                )
            }
            guard NSWorkspace.shared.open(folder) else {
                throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path(percentEncoded: false)])
            }
        } catch {
            let title = String(localized: "The settings folder can’t be shown")
            FailureAlert.show(title, error.localizedDescription, over: NSApp.keyWindow)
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

    func changeDisplay(_ change: (inout DisplaySettings) -> Void) {
        SettingsAlert.showIfNeeded(for: .settings) {
            try Settings.shared.changeDisplay(change)
        }
    }
}
#endif
