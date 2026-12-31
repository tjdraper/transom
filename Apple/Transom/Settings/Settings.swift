#if os(macOS)
import Foundation
import os

/// How the app looks and behaves, from the files in one folder (§9 of the plan).
final class Settings {
    private static let logger = Logger(subsystem: "transom.app", category: "settings")

    static let shared = Settings(folder: folderOnThisDevice)

    // The tests run inside the app, and never use the real one.
    private static var folderOnThisDevice: URL {
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return isTesting
            ? FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
            : URL.applicationSupportDirectory.appending(path: "Transom/Settings")
    }

    let folder: URL
    private let file: SettingsFile
    // Those of Linux have a file of their own.
    private let shortcutsFile: SettingsFile
    private(set) var display: DisplaySettings
    private(set) var shortcuts: ShortcutSettings
    /// Called once `display` has changed.
    var onDisplayChange: (() -> Void)?
    /// Called once `shortcuts` has changed.
    var onShortcutsChange: (() -> Void)?

    init(folder: URL) {
        self.folder = folder
        file = SettingsFile(url: folder.appending(path: "settings.json"))
        do {
            display = DisplaySettings(try file.read())
        } catch {
            display = DisplaySettings()
            Self.logger.error("the settings can't be read, so the first ones are used")
        }
        shortcutsFile = SettingsFile(url: folder.appending(path: "shortcuts-apple.json"))
        do {
            shortcuts = ShortcutSettings(try shortcutsFile.read())
        } catch {
            shortcuts = ShortcutSettings()
            Self.logger.error("the shortcuts can't be read, so the first ones are used")
        }
    }

    /// Gives commands other shortcuts, or their own again when there's none given. It throws as `changeDisplay`
    /// does.
    func changeShortcuts(_ changes: [(command: Command, shortcuts: [Shortcut]?)]) throws {
        var written: [String: Any] = [:]
        var removed: Set<String> = []
        for (command, new) in changes {
            shortcuts.change(command, to: new)
            if let changed = shortcuts.changed[command.id] {
                written[command.id] = changed.map(\.text)
            } else {
                removed.insert(command.id)
            }
        }
        onShortcutsChange?()
        try shortcutsFile.change(written, removing: removed)
    }

    /// Changes how files look, now and after a relaunch. It throws when that can't be kept, and then it's only
    /// until the app quits.
    func changeDisplay(_ change: (inout DisplaySettings) -> Void) throws {
        let before = display
        change(&display)
        let changes = display.changes(since: before)
        guard !changes.isEmpty else {
            return
        }
        onDisplayChange?()
        try file.change(changes)
    }
}
#endif
