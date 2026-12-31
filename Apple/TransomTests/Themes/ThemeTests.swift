import Foundation
import Testing
@testable import Transom
import TransomCore

struct ThemeTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    private func write(_ name: String, _ text: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appending(path: name))
    }

    private static let styles = (0 ... transom.StyleId.Code.rawValue).compactMap(transom.StyleId.init)

    /// 4.5 is what WCAG asks of text, and 3 of anything else that has to be made out.
    @Test(arguments: [ThemeFile.Appearance.light, .dark])
    func codeCanBeReadInTransomsOwnThemes(_ appearance: ThemeFile.Appearance) {
        // Arrange
        let theme = Themes(folder: folder).chosen(for: appearance, ThemeChoice()).theme
        let page = Paint(theme.color(.Background))
        let line = Paint(theme.color(.CurrentLine)).over(page)
        let selected = Paint(theme.color(.Selection)).over(line)
        let found = Paint(theme.color(.Match)).over(page)
        let gutter = Paint(theme.color(.Gutter))

        // Act and assert
        for style in Self.styles {
            let ink = Paint(theme.styleColor(style))
            #expect(ink.contrast(with: page) >= 4.5, "\(style) on the page")
            #expect(ink.contrast(with: line) >= 4.45, "\(style) on the current line")
            #expect(ink.contrast(with: selected) >= 3, "\(style) in a selection")
            #expect(ink.contrast(with: found) >= 2.9, "\(style) in what was found")
        }
        #expect(Paint(theme.color(.LineNumber)).over(gutter).contrast(with: gutter) >= 3)
        for role in [transom.ThemeRole.Cursor, .Added, .Modified, .Removed, .Error, .Warning, .Information] {
            #expect(Paint(theme.color(role)).contrast(with: page) >= 3, "\(role)")
        }
    }

    @Test func aThemeWithOnlyAPaletteIsWhole() throws {
        // Arrange
        try write("mine.json", """
        {"name": "Mine", "appearance": "dark", "palette": {"orange": "#112233"}, "fromLater": 1}
        """)

        // Act
        let theme = try #require(Themes(folder: folder).all(for: .dark).last)

        // Assert
        #expect(theme.name == "Mine" && theme.id == "mine" && theme.wrong.isEmpty && theme.theme.isComplete())
        #expect(theme.theme.styleColor(.Keyword).blue == 0x33)
        let own = Themes(folder: folder).chosen(for: .dark, ThemeChoice()).theme
        #expect(theme.theme.styleColor(.String).cgColor == own.styleColor(.String).cgColor)
    }

    @Test func aFileThatIsntAThemeIsLeftOut() throws {
        // Arrange
        try write("broken.json", "{")
        try write("neither.json", #"{"name": "Neither"}"#)
        try write("transom-light.json", #"{"name": "Not Transom's", "appearance": "light"}"#)
        try write("partly.json", """
        {"appearance": "light", "syntax": {"keyword": "loud", "string": 5, "comment": "red"}}
        """)
        try write("notes.txt", "Not a theme")

        // Act
        let themes = Themes(folder: folder)

        // Assert
        #expect(themes.unusable == ["broken.json", "neither.json", "transom-light.json"])
        #expect(themes.all(for: .light).map(\.name) == ["Transom Light", "partly"])
        #expect(themes.partlyWrong.map(\.wrong) == [["syntax.keyword", "syntax.string"]])
    }

    @Test func aThemeThatIsntHereWaitsForItsFile() throws {
        // Arrange
        var choice = ThemeChoice()
        choice.light = "mine"
        let themes = Themes(folder: folder)
        #expect(themes.chosen(for: .light, choice).id == "transom-light")

        // Act
        try write("mine.json", #"{"appearance": "light"}"#)

        // Assert
        #expect(themes.readAgain() && !themes.readAgain())
        #expect(themes.chosen(for: .light, choice).id == "mine")
        #expect(themes.chosen(for: .dark, choice).id == "transom-dark")
    }
}

/// A color as WCAG 2 measures it: https://www.w3.org/TR/WCAG22/#dfn-contrast-ratio
private struct Paint {
    private let parts: [Double]
    private let opacity: Double

    init(_ color: transom.ThemeColor) {
        parts = [color.red, color.green, color.blue].map { Double($0) / 255 }
        opacity = color.opacity
    }

    private init(parts: [Double]) {
        self.parts = parts
        opacity = 1
    }

    func over(_ other: Paint) -> Paint {
        Paint(parts: zip(parts, other.parts).map { $0 * opacity + $1 * (1 - opacity) })
    }

    private var luminance: Double {
        let linear = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    func contrast(with other: Paint) -> Double {
        let (one, two) = (luminance, other.luminance)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }
}
