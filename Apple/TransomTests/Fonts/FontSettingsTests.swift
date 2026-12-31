import Foundation
import Testing
@testable import Transom

struct FontSettingsTests {
    private let home = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    private var file: URL {
        home.appending(path: "Settings/settings.json")
    }

    @Test func fontsComeBackWithTheirSettings() async throws {
        // Arrange
        let settings = Settings(home: home)

        // Act
        try settings.changeDisplay { $0.fonts.chosen = [.init(name: "Menlo", size: 15), .init(name: "Not Here")] }
        try settings.changeDisplay { display in
            display.fonts.change(0) { font in
                (0 ..< 4).forEach { _ in font.stepLineSpacing(isUp: true) }
                font.hasLigatures = true
            }
            display.fonts.change(nil) { $0.changeSize(by: -1) }
            display.themes.dark = "mine"
        }
        await settings.settled()

        // Assert
        #expect(Settings(home: home).display == Settings(home: home).display)
        let fonts = Settings(home: home).display.fonts
        #expect(fonts.chosen.map(\.name) == ["Menlo", "Not Here"] && fonts.chosen.map(\.size) == [15, 13])
        #expect(fonts.chosen.map(\.lineSpacing) == [1.6, 1.25] && fonts.chosen.map(\.hasLigatures) == [true, false])
        #expect(fonts.system.size == 12 && Settings(home: home).display.themes.dark == "mine")
        let written = try String(contentsOf: file, encoding: .utf8)
        #expect(written.contains("\"lineSpacing\" : 1.6,"))
    }

    @Test func whatIsntKnownAboutAFontIsKept() async throws {
        // Arrange
        try write(#"{"fonts": [{"name": "Not Here", "size": 400, "weight": "medium"}, {"size": 12}]}"#, to: file)
        let settings = Settings(home: home)

        // Act
        try settings.changeDisplay { $0.fonts.chosen.insert(.init(name: "Menlo"), at: 0) }
        await settings.settled()

        // Assert
        let fonts = try #require(
            try SettingsValues(try Data(contentsOf: file)).settings["fonts"] as? [[String: Any]]
        )
        #expect(fonts.map { $0["name"] as? String } == ["Menlo", "Not Here"])
        #expect(fonts.last?["weight"] as? String == "medium" && fonts.last?["size"] as? Double == 13)
    }

    @Test func spaceBetweenLinesGoesInWholeSteps() {
        // Arrange
        var font = FontSettings.Choice()
        var seen: [CGFloat] = []

        // Act
        (0 ..< 3).forEach { _ in
            font.stepLineSpacing(isUp: true)
            seen.append(font.lineSpacing)
        }
        (0 ..< 6).forEach { _ in
            font.stepLineSpacing(isUp: false)
            seen.append(font.lineSpacing)
        }

        // Assert
        #expect(seen == [1.3, 1.4, 1.5, 1.4, 1.3, 1.2, 1.1, 1, 1])
    }
}
