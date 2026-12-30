#if os(macOS)
import AppKit

/// Says when a setting couldn't be kept.
enum SettingsAlert {
    static func showIfNeeded(for fileName: String, _ change: () throws -> Void) {
        let title = String(localized: "This choice lasts until you quit Transom")
        do {
            try change()
        } catch is SettingsFile.Unreadable {
            FailureAlert.show(
                title,
                String(localized: """
                It can’t be kept, because \(fileName) isn’t valid JSON. Transom leaves the file as it is, \
                so you can correct it.
                """),
                over: NSApp.keyWindow
            )
        } catch {
            FailureAlert.show(title, error.localizedDescription, over: NSApp.keyWindow)
        }
    }
}
#endif
