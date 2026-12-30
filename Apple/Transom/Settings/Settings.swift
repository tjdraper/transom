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

    private let file: SettingsFile
    private(set) var display: DisplaySettings
    /// Called once `display` has changed.
    var onDisplayChange: (() -> Void)?

    init(folder: URL) {
        file = SettingsFile(url: folder.appending(path: "settings.json"))
        do {
            display = DisplaySettings(try file.read())
        } catch {
            display = DisplaySettings()
            Self.logger.error("the settings can't be read, so the first ones are used")
        }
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
