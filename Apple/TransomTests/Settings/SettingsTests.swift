import Foundation
import Testing
@testable import Transom

struct SettingsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    private var file: URL {
        folder.appending(path: "settings.json")
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    @Test func aChoiceComesBack() throws {
        // Arrange
        let settings = Settings(folder: folder)
        var changes = 0
        settings.onDisplayChange = { changes += 1 }

        // Act
        try settings.changeDisplay { $0[.wrapLines] = true }
        try settings.changeDisplay { $0.invisibles = .always }
        try settings.changeDisplay { $0.invisibles = .always }

        // Assert. Only what was chosen is in the file.
        #expect(changes == 2)
        #expect(Settings(folder: folder).display == settings.display)
        #expect(settings.display[.wrapLines] && settings.display[.breadcrumbs])
        let written = try String(contentsOf: file, encoding: .utf8)
        #expect(written == "{\n  \"invisibles\" : \"always\",\n  \"wrapLines\" : true\n}\n")
    }

    @Test func whatIsntKnownIsKept() throws {
        // Arrange
        try write(#"{"fromLater": {"a": [1, 2.5]}, "ruler": "yes", "rulerColumn": 0, "breadcrumbs": false}"#)

        // Act
        let settings = Settings(folder: folder)
        try settings.changeDisplay { $0[.wrapLines] = true }

        // Assert. A value that isn't one is as it is at first.
        #expect(settings.display[.ruler] && settings.display.rulerColumn == 120 && !settings.display[.breadcrumbs])
        let written = try SettingsFile(url: file).read()
        #expect(written["fromLater"] as? NSDictionary == ["a": [1, 2.5]])
        #expect(written["ruler"] as? String == "yes")
    }

    @Test func aFileThatCantBeReadIsLeftAlone() throws {
        // Arrange
        let broken = "{\"wrapLines\": true,"
        try write(broken)

        // Act and assert. The choice still holds until the app quits.
        let settings = Settings(folder: folder)
        #expect(throws: SettingsFile.Unreadable.self) {
            try settings.changeDisplay { $0[.lineNumbers] = false }
        }
        #expect(!settings.display[.lineNumbers])
        #expect(try String(contentsOf: file, encoding: .utf8) == broken)
    }
}
