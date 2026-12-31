import Foundation
import Testing
@testable import Transom

struct PaletteSearchTests {
    private let entries = Command.all.map { PaletteEntry($0, title: $0.title) }

    private func found(_ typed: String, recent: [String] = []) -> [String] {
        PaletteSearch.matches(for: typed, in: entries, recent: recent).map(\.id)
    }

    @Test func aCommandIsFoundByAnyPartOfItsName() {
        #expect(found("wrap").first == "display.wrapLines")
        #expect(found("gtl").first == "goToLine")
        #expect(found("bracket").first == "goToMatchingBracket")
        #expect(found("line go").first == "goToLine")
        #expect(found("returns always").first == "invisibles.always")
        #expect(found("xyzzy").isEmpty)
    }

    @Test func theOnesUsedLatelyComeFirst() {
        #expect(found("", recent: ["zoom", "quit"]).prefix(3) == ["zoom", "quit", "about"])
        #expect(found("save", recent: ["saveCopy"]).prefix(2) == ["save", "saveCopy"], "but not before a whole name")
        #expect(found("sav", recent: ["saveCopy"]).first == "saveCopy")
    }

    @Test func whatCannotRunComesLast() {
        // Arrange
        let entries = Command.all.map { PaletteEntry($0, title: $0.title, isEnabled: $0.id != "save") }

        // Act
        let found = PaletteSearch.matches(for: "save", in: entries, recent: ["save"])

        // Assert
        #expect(found.last?.id == "save" && found.count > 3)
    }

    @Test func whatWasTypedIsMarked() throws {
        let match = try #require(PaletteSearch.matches(for: "wr lines", in: entries, recent: []).first)
        #expect(match.name.parts.map(\.text) == ["Wr", "ap ", "Lines"])
        #expect(match.name.parts.map(\.isTyped) == [true, false, true])
    }

    @Test func recentCommandsAreKeptOnceEach() throws {
        // Arrange
        let name = "TransomTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let recent = RecentCommands(defaults: defaults)

        // Act
        for id in ["save", "quit", "save"] + (1 ... 30).map({ "c\($0)" }) + ["quit"] {
            recent.add(id)
        }

        // Assert
        #expect(recent.ids.count == 20 && recent.ids.prefix(2) == ["quit", "c30"])
        #expect(recent.ids.filter { $0 == "quit" }.count == 1)
    }
}
