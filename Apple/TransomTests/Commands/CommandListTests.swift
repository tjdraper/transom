import AppKit
import Testing
@testable import Transom

struct CommandListTests {
    @Test func everyCommandHasItsOwnID() {
        #expect(Set(Command.all.map(\.id)).count == Command.all.count)
    }

    /// The editor takes its own first, so one of those can be the same as one that works elsewhere.
    @Test func noTwoCommandsInOnePlaceShareAShortcut() {
        for isEditing in [true, false] {
            let commands = Command.all.filter { EditorCanvas.instancesRespond(to: $0.action) == isEditing }
            let shortcuts = commands.compactMap(\.shortcut).map { "\($0.key) \($0.modifiers.rawValue)" }
            #expect(Set(shortcuts).count == shortcuts.count)
        }
    }

    @Test func everyCommandIsInTheMenuBar() throws {
        // Act
        MainMenu.install(recentProjects: NoRecentProjects())

        // Assert
        let menu = try #require(NSApp.mainMenu)
        let shown = Set(Self.items(in: menu).compactMap { $0.identifier?.rawValue })
        #expect(Set(Command.all.map(\.id)).subtracting(shown).isEmpty)
    }

    @Test func aSharedShortcutIsShownWhereItWorks() throws {
        // Arrange
        MainMenu.install(recentProjects: NoRecentProjects())
        let items = Self.items(in: try #require(NSApp.mainMenu))
        let inEditor = try #require(items.first { $0.identifier?.rawValue == "removeLines" })
        let inTree = try #require(items.first { $0.identifier?.rawValue == "moveToTrash" })

        // Act and assert
        MainMenu.showSharedShortcuts(inEditor: true)
        #expect(inEditor.keyEquivalent == "\u{8}" && inTree.keyEquivalent.isEmpty)
        MainMenu.showSharedShortcuts(inEditor: false)
        #expect(inEditor.keyEquivalent.isEmpty && inTree.keyEquivalent == "\u{8}")
    }

    @Test func aShortcutGoesByItsKey() throws {
        // Arrange. Shift and Option change what these keys type.
        func event(_ keyCode: UInt16, _ typed: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                context: nil, characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: keyCode
            ))
        }

        // Act
        let upward = EditorShortcuts.command(for: try event(126, "\u{F700}", [.option, .shift, .numericPad, .function]))
        let backward = EditorShortcuts.command(for: try event(48, "\u{19}", .shift))
        let deleting = EditorShortcuts.command(for: try event(51, "\u{7F}", .command))
        let plain = EditorShortcuts.command(for: try event(48, "\t", []))

        // Assert
        #expect(upward?.id == "moveLinesUp")
        #expect(backward?.id == "outdentLines")
        #expect(deleting?.id == "removeLines")
        #expect(plain == nil)
    }

    private static func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items(in:)) ?? []) }
    }
}

private final class NoRecentProjects: NSObject, NSMenuDelegate {}
