import Foundation
import Testing
@testable import Transom

struct SettingsTests {
    private let home = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    private var file: URL {
        home.appending(path: "Settings/settings.json")
    }

    @Test func aChoiceComesBack() async throws {
        // Arrange
        let settings = Settings(home: home)
        var changes = 0
        settings.onDisplayChange = { changes += 1 }

        // Act
        try settings.changeDisplay { $0[.wrapLines] = true }
        try settings.changeDisplay { $0.invisibles = .always }
        try settings.changeDisplay { $0.invisibles = .always }
        await settings.settled()

        // Assert. Only what was chosen is in the file.
        #expect(changes == 2)
        #expect(Settings(home: home).display == settings.display)
        #expect(settings.display[.wrapLines] && settings.display[.breadcrumbs])
        let written = try SettingsValues(try Data(contentsOf: file))
        #expect(written.settings as NSDictionary == ["invisibles": "always", "wrapLines": true])
        #expect(!settings.display[.followOpenFile])
    }

    @Test func whatIsntKnownIsKept() async throws {
        // Arrange
        try write(#"{"fromLater": {"a": [1, 2.5]}, "ruler": "yes", "rulerColumn": 0, "breadcrumbs": false}"#, to: file)

        // Act
        let settings = Settings(home: home)
        try settings.changeDisplay { $0[.wrapLines] = true }
        await settings.settled()

        // Assert. A value that isn't one is as it is at first.
        #expect(settings.display[.ruler] && settings.display.rulerColumn == 120 && !settings.display[.breadcrumbs])
        let written = try SettingsValues(try Data(contentsOf: file)).settings
        #expect(written["fromLater"] as? NSDictionary == ["a": [1, 2.5]])
        #expect(written["ruler"] as? String == "yes")
    }

    @Test func aFileThatCantBeReadIsLeftAlone() async throws {
        // Arrange
        try write(#"{"wrapLines": true}"#, to: file)
        _ = Settings(home: home)
        let broken = "{\"wrapLines\": false,"
        try write(broken, to: file)

        // Act
        let settings = Settings(home: home)
        try settings.changeDisplay { $0[.lineNumbers] = false }
        await settings.settled()

        // Assert. The last settings go on, with what's chosen meanwhile, also after a relaunch.
        #expect(settings.found.files[.settings] == .unreadable)
        #expect(try String(contentsOf: file, encoding: .utf8) == broken)
        let relaunched = Settings(home: home)
        #expect(relaunched.display[.wrapLines] && !relaunched.display[.lineNumbers])

        // Once it's corrected, it gets what was chosen.
        try write(#"{"wrapLines": false}"#, to: file)
        let corrected = Settings(home: home)
        #expect(!corrected.display[.wrapLines] && !corrected.display[.lineNumbers])
        #expect(try SettingsValues(try Data(contentsOf: file)).settings["lineNumbers"] as? Bool == false)
    }

    @Test func settingsTakenOutByHandAreAsAtFirst() async throws {
        // Arrange
        let settings = Settings(home: home)
        try settings.changeDisplay { $0[.wrapLines] = true }
        await settings.settled()

        // Act
        try FileManager.default.removeItem(at: file)

        // Assert
        #expect(!Settings(home: home).display[.wrapLines])
    }

    @Test func shortcutsOfTheirOwnComeBack() async throws {
        // Arrange
        let command = try #require(Command.withID("save"))
        let shortcut = try #require(Shortcut("ctrl+f5"))
        let settings = Settings(home: home)

        // Act and assert
        try settings.changeShortcuts([(command, [shortcut])])
        #expect(Settings(home: home).shortcuts.of(command) == [shortcut])
        try settings.changeShortcuts([(command, nil)])
        #expect(!Settings(home: home).shortcuts.isChanged(command))
    }
}

func write(_ text: String, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file, options: .atomic)
}
