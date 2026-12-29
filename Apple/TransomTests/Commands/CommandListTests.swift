import AppKit
import Testing
@testable import Transom

struct CommandListTests {
    @Test func everyCommandHasItsOwnID() {
        #expect(Set(Command.all.map(\.id)).count == Command.all.count)
    }

    @Test func noTwoCommandsShareAShortcut() {
        let shortcuts = Command.all.compactMap(\.shortcut).map { "\($0.key) \($0.modifiers.rawValue)" }
        #expect(Set(shortcuts).count == shortcuts.count)
    }

    @Test func everyCommandIsInTheMenuBar() throws {
        // Act
        MainMenu.install(recentProjects: NoRecentProjects())

        // Assert
        let menu = try #require(NSApp.mainMenu)
        let shown = Set(Self.items(in: menu).compactMap { $0.identifier?.rawValue })
        #expect(Set(Command.all.map(\.id)).subtracting(shown).isEmpty)
    }

    private static func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items(in:)) ?? []) }
    }
}

private final class NoRecentProjects: NSObject, NSMenuDelegate {}
