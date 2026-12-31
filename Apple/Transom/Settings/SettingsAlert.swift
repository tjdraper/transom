#if os(macOS)
import AppKit

/// Says when a setting couldn't be kept, or couldn't be put in the settings folder.
enum SettingsAlert {
    /// The files that someone was told about already.
    private static var known: Set<SettingsFile> = []

    static func showIfNeeded(for file: SettingsFile, _ change: () throws -> Void) {
        do {
            try change()
        } catch {
            let title = String(localized: "This choice lasts until you quit Transom")
            FailureAlert.show(title, error.localizedDescription, over: NSApp.keyWindow)
            return
        }
        guard Settings.shared.found.files[file] == .unreadable else {
            known.remove(file)
            return
        }
        if known.insert(file).inserted {
            FailureAlert.show(
                String(localized: "This choice isn’t in the settings folder yet"),
                String(localized: """
                It can’t go in \(file.rawValue), which isn’t valid JSON. Transom leaves the file as it is, so you can \
                correct it. Until then, your choice is kept on this Mac.
                """),
                over: NSApp.keyWindow
            )
        }
    }
}
#endif
