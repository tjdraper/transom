import Foundation
import Testing
@testable import Transom

/// Two devices, each with a home of its own, that share a folder.
struct SharedSettingsTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    private var folder: URL {
        root.appending(path: "Shared", directoryHint: .isDirectory)
    }

    private var file: URL {
        folder.appending(path: "settings.json")
    }

    private func device(_ name: String) -> Settings {
        Settings(home: root.appending(path: name))
    }

    /// One that has chosen the folder.
    private func sharing(_ name: String, bringingThese: Bool = false) async throws -> Settings {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings = device(name)
        try await settings.use(folder, bringingThese: bringingThese)
        await settings.settled()
        return settings
    }

    /// Waits for the watcher, which has no other way of saying that it has heard.
    private func wait(until isSo: () -> Bool) async {
        for _ in 0 ..< 200 where !isSo() {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    @Test func aChangeOnOneShowsOnTheOther() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        let second = try await sharing("second")
        var changes = 0
        second.onDisplayChange = { changes += 1 }

        // Act
        try first.changeDisplay { $0[.wrapLines] = true }
        await wait { second.display[.wrapLines] }

        // Assert
        #expect(second.display[.wrapLines] && changes == 1)

        // And a file that's added, and taken away
        var fileChanges = 0
        second.onFilesChange = { fileChanges += 1 }
        try write("{}", to: folder.appending(path: "Themes/mine.json"))
        await wait { fileChanges == 1 }
        let copy = second.filesInUse.appending(path: "Themes/mine.json")
        #expect(FileManager.default.fileExists(atPath: copy.path))
        try FileManager.default.removeItem(at: folder.appending(path: "Themes/mine.json"))
        await wait { fileChanges == 2 }
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }

    @Test func twoChangesAtOnceAreBothKept() async throws {
        // Arrange. The second's change is in the file that its cloud put beside the one that won.
        let first = try await sharing("first", bringingThese: true)
        try first.changeDisplay { $0[.wrapLines] = true }
        await first.settled()
        let before = try Data(contentsOf: file)
        var theirs = try SettingsValues(before)
        theirs.change(["ruler": false], at: .now.addingTimeInterval(5))
        try first.changeDisplay { $0.invisibles = .never }
        await first.settled()

        // Act
        let lost = folder.appending(path: "settings (Desk's conflicted copy 2026-12-31).json")
        try theirs.written().write(to: lost)
        first.synchronize()
        await first.settled()

        // Assert
        let written = try SettingsValues(try Data(contentsOf: file)).settings
        #expect(written as NSDictionary == ["wrapLines": true, "invisibles": "never", "ruler": false])
        #expect(!first.display[.ruler] && first.display.invisibles == .never)
        #expect(!FileManager.default.fileExists(atPath: lost.path))
    }

    @Test func otherFilesBesideItAreLeftAlone() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        let backup = folder.appending(path: "settings (backup).json")
        try write(#"{"ruler": false}"#, to: backup)

        // Act
        first.synchronize()
        await first.settled()

        // Assert
        #expect(first.display[.ruler] && FileManager.default.fileExists(atPath: backup.path))
    }

    @Test func aFolderThatsGoneChangesNothing() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        try first.changeDisplay { $0[.wrapLines] = true }
        try write("{}", to: folder.appending(path: "Themes/mine.json"))
        first.synchronize()
        await first.settled()
        let away = root.appending(path: "Away")
        try FileManager.default.moveItem(at: folder, to: away)

        // Act. It's also so after a relaunch.
        let relaunched = device("first")
        await relaunched.settled()
        try relaunched.changeDisplay { $0[.ruler] = false }
        await relaunched.settled()

        // Assert. The folder isn't made again, since its disk may only be away.
        #expect(relaunched.found.problem == .notFound && relaunched.display[.wrapLines])
        let copy = relaunched.filesInUse.appending(path: "Themes/mine.json")
        #expect(FileManager.default.fileExists(atPath: copy.path))
        #expect(!FileManager.default.fileExists(atPath: folder.path))

        // Once it's back, without a relaunch, it gets what was changed.
        try FileManager.default.moveItem(at: away, to: folder)
        await wait { relaunched.found.problem == nil }
        await relaunched.settled()
        let written = try SettingsValues(try Data(contentsOf: file)).settings
        #expect(written as NSDictionary == ["wrapLines": true, "ruler": false])
    }

    @Test func aFileThatsGoneFromTheFolderChangesNothing() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        try first.changeDisplay { $0[.wrapLines] = true }
        await first.settled()

        // Act
        try FileManager.default.removeItem(at: file)
        first.synchronize()
        await first.settled()

        // Assert. The next change brings all of it back.
        #expect(first.display[.wrapLines])
        try first.changeDisplay { $0[.ruler] = false }
        await first.settled()
        let written = try SettingsValues(try Data(contentsOf: file)).settings
        #expect(written as NSDictionary == ["wrapLines": true, "ruler": false])
    }

    @Test func aBrokenFileIsLeftAloneAndTheLastSettingsGoOn() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        try first.changeDisplay { $0[.wrapLines] = true }
        await first.settled()

        // Act
        try write("{", to: file)
        first.synchronize()
        await first.settled()
        try first.changeDisplay { $0[.ruler] = false }
        await first.settled()

        // Assert
        #expect(first.found.files[.settings] == .unreadable && first.display[.wrapLines] && !first.display[.ruler])
        #expect(try String(contentsOf: file, encoding: .utf8) == "{")
    }

    @Test func aValueOfItsOwnStaysHere() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        let second = try await sharing("second")
        let save = try #require(Command.withID("save"))

        // Act
        try first.setOnlyHere(true, ["rulerColumn"], in: .settings)
        try first.changeDisplay { $0.rulerColumn = 80 }
        try first.changeDisplay { $0[.wrapLines] = true }
        try first.setOnlyHere(true, [save.id], in: .shortcuts)
        try first.changeShortcuts([(save, [])])
        await first.settled()
        second.synchronize()
        await second.settled()

        // Assert
        #expect(second.display.rulerColumn == 120 && second.display[.wrapLines])
        #expect(first.display.rulerColumn == 80 && first.shortcuts.of(save).isEmpty)
        #expect(second.shortcuts.of(save) == save.standardShortcuts)
        let relaunched = device("first")
        #expect(relaunched.display.rulerColumn == 80 && relaunched.isOnlyHere("rulerColumn", in: .settings))

        // A shared one that changes has no say here, until it's followed again.
        try second.changeDisplay { $0.rulerColumn = 100 }
        await second.settled()
        first.synchronize()
        await first.settled()
        #expect(first.display.rulerColumn == 80)
        try first.setOnlyHere(false, ["rulerColumn"], in: .settings)
        #expect(first.display.rulerColumn == 100)
    }

    // MARK: Choosing the folder

    @Test func anEmptyFolderGetsWhatsHere() async throws {
        // Arrange
        let first = device("first")
        try first.changeDisplay { $0[.wrapLines] = true }
        try write("{}", to: root.appending(path: "first/Settings/Themes/mine.json"))
        first.synchronize()
        await first.settled()
        try write("Not a setting", to: folder.appending(path: "notes.txt"))

        // Act
        let contents = try await first.look(in: folder)
        try await first.use(folder, bringingThese: true)

        // Assert
        #expect(!contents.hasSettings && contents.hasOtherThings)
        #expect(try SettingsValues(try Data(contentsOf: file)).settings["wrapLines"] as? Bool == true)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(names == ["Fonts", "Themes", "notes.txt", "settings.json"])
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Themes/mine.json").path))
        #expect(try await first.look(in: folder).hasSameSettings)
    }

    @Test func whenBothHaveSomeOneIsKept() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        try first.changeDisplay { $0[.wrapLines] = true }
        try write("{}", to: folder.appending(path: "Themes/theirs.json"))
        await first.settled()
        let second = device("second")
        try second.changeDisplay { $0[.ruler] = false }
        await second.settled()
        let third = device("third")
        try third.changeDisplay { $0.rulerColumn = 80 }
        await third.settled()

        // Act and assert
        let contents = try await second.look(in: folder)
        #expect(second.hasSettings && contents.hasSettings && !contents.hasSameSettings)
        try await second.use(folder, bringingThese: false)
        #expect(second.display[.wrapLines] && second.display[.ruler])

        // The other way around, the folder's own themes stay.
        try await third.use(folder, bringingThese: true)
        #expect(!third.display[.wrapLines] && third.display.rulerColumn == 80)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Themes/theirs.json").path))
        first.synchronize()
        await first.settled()
        #expect(!first.display[.wrapLines] && first.display.rulerColumn == 80)
    }

    @Test func aFolderWithABrokenFileIsntUsed() async throws {
        // Arrange
        try write("{", to: file)
        let first = device("first")
        try first.changeDisplay { $0[.wrapLines] = true }

        // Act and assert
        await #expect(throws: Settings.UnusableFolder.self) { try await first.use(folder, bringingThese: true) }
        #expect(first.display[.wrapLines] && !first.folder.isShared)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{")
    }

    @Test func keepingThemHereAgainTakesThemAlong() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        try first.changeDisplay { $0[.wrapLines] = true }
        try first.setOnlyHere(true, ["rulerColumn"], in: .settings)
        try first.changeDisplay { $0.rulerColumn = 80 }
        await first.settled()

        // Act
        try await first.use(nil, bringingThese: true)
        try first.changeDisplay { $0[.ruler] = false }
        await first.settled()

        // Assert
        let relaunched = device("first")
        #expect(!relaunched.folder.isShared && relaunched.display == first.display)
        #expect(relaunched.display[.wrapLines] && relaunched.display.rulerColumn == 80)
        #expect(!relaunched.isOnlyHere("rulerColumn", in: .settings))
        let theirs = try SettingsValues(try Data(contentsOf: file)).settings
        #expect(theirs as NSDictionary == ["wrapLines": true])
    }

    /// As iCloud Drive marks everything inside a folder whose own name starts with a dot.
    @Test func filesMarkedHiddenAreFound() async throws {
        // Arrange
        let first = try await sharing("first", bringingThese: true)
        try write("{}", to: folder.appending(path: "Themes/Mine/mine.json"))
        try write("{}", to: folder.appending(path: "Themes/.trash/old.json"))
        try write("", to: folder.appending(path: "Themes/.DS_Store"))
        var hidden = URLResourceValues()
        hidden.isHidden = true
        for name in ["Themes", "Themes/Mine", "Themes/Mine/mine.json"] {
            var place = folder.appending(path: name)
            try place.setResourceValues(hidden)
        }

        // Act
        first.synchronize()
        await first.settled()

        // Assert
        #expect(FileStamp.themesAndFonts(in: first.filesInUse).map(\.name) == ["Themes/Mine/mine.json"])
    }

    @Test func aLinkInThemesOrFontsIsntFollowed() async throws {
        // Arrange. Whoever can write to the folder could point one anywhere.
        let first = try await sharing("first", bringingThese: true)
        let secret = root.appending(path: "secret.json")
        try write("{}", to: secret)

        // Act
        try FileManager.default.createSymbolicLink(
            at: folder.appending(path: "Themes/link.json"), withDestinationURL: secret
        )
        first.synchronize()
        await first.settled()

        // Assert
        let copy = first.filesInUse.appending(path: "Themes/link.json")
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }
}
