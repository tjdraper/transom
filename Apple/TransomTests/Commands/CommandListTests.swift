import AppKit
import Testing
@testable import Transom

struct CommandListTests {
    @Test func everyCommandHasItsOwnID() {
        #expect(Set(Command.all.map(\.id)).count == Command.all.count)
        #expect(Command.all.allSatisfy { !$0.title.isEmpty })
    }

    @Test func noTwoCommandsShareAShortcutInTheSamePlace() {
        let settings = ShortcutSettings()
        #expect(Command.all.filter(settings.hasConflict).map(\.id) == [])
    }

    /// Two that say they work in different places can have the same shortcut, so it has to be so.
    @Test func aCommandWorksWhereTheListSays() {
        for command in Command.all {
            let isEditors = EditorCanvas.instancesRespond(to: command.action)
            let isTrees = FileTreePane.instancesRespond(to: command.action)
            let isWindows = EditorWindowController.instancesRespond(to: command.action)
            switch command.place {
            case .editor: #expect(isEditors && !isTrees && !isWindows, "\(command.id)")
            case .tree: #expect(isTrees && !isEditors && !isWindows, "\(command.id)")
            case .viewer: #expect(EditorWindowController.zooming.contains(command.action), "\(command.id)")
            case nil: #expect(isWindows || !isEditors || isTrees || command.menus == ["Edit"], "\(command.id)")
            }
        }
    }

    @Test func everyCommandIsInTheMenuBarAndThePalette() throws {
        // Act
        MainMenu.install(recentProjects: NoRecentProjects(), scratchFiles: NoRecentProjects())
        MainMenu.update()

        // Assert
        let menu = try #require(NSApp.mainMenu)
        let shown = Self.items(in: menu).filter { !$0.isHidden }.compactMap { $0.identifier?.rawValue }
        let listed = PaletteSearch.matches(for: "", in: PaletteEntry.current(), recent: []).map(\.id)
        #expect(Set(Command.all.map(\.id)).subtracting(shown).isEmpty)
        #expect(Set(listed) == Set(Command.all.map(\.id)))
        #expect(menu.items.compactMap(\.submenu?.title) == [
            "Transom", "File", "Edit", "Selection", "View", "Go", "Code", "Format", "Window", "Help",
        ])
    }

    @Test func aSharedShortcutIsShownWhereItWorks() throws {
        // Arrange
        MainMenu.install(recentProjects: NoRecentProjects(), scratchFiles: NoRecentProjects())
        let inEditor = try #require(Self.item("removeLines"))
        let inTree = try #require(Self.item("moveToTrash"))

        // Act and assert
        MainMenu.showShortcuts(in: Command.Focus(place: .editor))
        #expect(inEditor.keyEquivalent == "\u{8}" && inTree.keyEquivalent.isEmpty)
        MainMenu.showShortcuts(in: .tree)
        #expect(inEditor.keyEquivalent.isEmpty && inTree.keyEquivalent == "\u{8}")
        MainMenu.showShortcuts(in: .unknown)
        #expect(inEditor.keyEquivalent.isEmpty && inTree.keyEquivalent == "\u{8}")
    }

    @Test func everyShortcutOfACommandIsInTheMenuBar() throws {
        // Arrange
        MainMenu.install(recentProjects: NoRecentProjects(), scratchFiles: NoRecentProjects())
        let command = try #require(Command.withID("showPalette"))

        // Act
        let items = Self.items(in: try #require(NSApp.mainMenu)).filter { $0.action == command.action }

        // Assert
        #expect(items.map(\.keyEquivalent) == ["p", "p"])
        #expect(items.map(\.keyEquivalentModifierMask) == [[.command, .shift], .command])
        #expect(items.map(\.isHidden) == [false, true] && items[1].allowsKeyEquivalentWhenHidden)
    }

    @Test func aRightClicksMenuKeepsItsGroupsApart() {
        let titles = MainMenu.contextMenu(of: .editor).items.map { $0.isSeparatorItem ? "-" : $0.title }
        #expect(titles == ["Cut", "Copy", "Paste", "Select All", "-", "Comment with Line Comment"])
    }

    private static func item(_ id: String) -> NSMenuItem? {
        Command.withID(id).flatMap(MainMenu.currentItem)
    }

    private static func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items(in:)) ?? []) }
    }
}

private final class NoRecentProjects: NSObject, NSMenuDelegate {}
