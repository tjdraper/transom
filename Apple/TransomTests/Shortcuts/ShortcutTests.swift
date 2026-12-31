import AppKit
import Testing
@testable import Transom

struct ShortcutTests {
    private func event(_ keyCode: UInt16, _ typed: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
            context: nil, characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: keyCode
        ))
    }

    @Test(arguments: [
        ("shift+cmd+s", "⇧⌘S"), ("ctrl+alt+shift+up", "⌃⌥⇧↑"), ("alt+r", "⌥R"), ("shift+f6", "⇧F6"),
        ("cmd+plus", "⌘+"), ("cmd+,", "⌘,"), ("shift+tab", "⇧⇥"), ("cmd+delete", "⌘⌫"), ("f5", "F5"),
    ])
    func aShortcutIsWrittenAsItsRead(text: String, symbols: String) throws {
        let shortcut = try #require(Shortcut(text))
        #expect(shortcut.text == text && shortcut.symbols == symbols)
    }

    @Test(arguments: ["", "s", "shift+s", "return", "up", "shift+up", "cmd", "cmd+", "super+s", "cmd+save", "space"])
    func whatHasToBeTypedIsNoShortcut(text: String) {
        #expect(Shortcut(text) == nil)
    }

    @Test func aShortcutGoesByItsKey() throws {
        // Arrange. Shift and Option change what these keys type.
        let settings = ShortcutSettings()
        func command(_ keyCode: UInt16, _ typed: String, _ modifiers: NSEvent.ModifierFlags) throws -> String? {
            try settings.shortcut(pressed: event(keyCode, typed, modifiers)).flatMap {
                settings.command(with: $0, in: Command.Focus(place: .editor))?.id
            }
        }

        // Act and assert
        #expect(try command(126, "\u{F700}", [.option, .shift, .numericPad, .function]) == "moveLinesUp")
        #expect(try command(48, "\u{19}", .shift) == "outdentLines")
        #expect(try command(51, "\u{7F}", .command) == "removeLines")
        #expect(try command(15, "®", .option) == "renameFile")
        #expect(try command(97, "\u{F709}", [.shift, .function]) == "renameFile")
        #expect(try command(48, "\t", []) == nil)
        #expect(try command(15, "r", []) == nil)
    }

    // The key codes are the same on every keyboard, and so is what AppKit says they type.
    private struct Key {
        let code: UInt16
        let typed: String
        let name: String
    }

    private static let keys = [
        Key(code: 126, typed: "\u{F700}", name: "up"), Key(code: 125, typed: "\u{F701}", name: "down"),
        Key(code: 123, typed: "\u{F702}", name: "left"), Key(code: 124, typed: "\u{F703}", name: "right"),
        Key(code: 115, typed: "\u{F729}", name: "home"), Key(code: 119, typed: "\u{F72B}", name: "end"),
        Key(code: 116, typed: "\u{F72C}", name: "pageup"), Key(code: 121, typed: "\u{F72D}", name: "pagedown"),
        Key(code: 51, typed: "\u{7F}", name: "delete"), Key(code: 117, typed: "\u{F728}", name: "forwarddelete"),
        Key(code: 36, typed: "\r", name: "return"), Key(code: 76, typed: "\u{3}", name: "return"),
        Key(code: 48, typed: "\t", name: "tab"), Key(code: 49, typed: " ", name: "space"),
        Key(code: 53, typed: "\u{1B}", name: "escape"), Key(code: 122, typed: "\u{F704}", name: "f1"),
        Key(code: 120, typed: "\u{F705}", name: "f2"), Key(code: 99, typed: "\u{F706}", name: "f3"),
        Key(code: 118, typed: "\u{F707}", name: "f4"), Key(code: 96, typed: "\u{F708}", name: "f5"),
        Key(code: 97, typed: "\u{F709}", name: "f6"), Key(code: 98, typed: "\u{F70A}", name: "f7"),
        Key(code: 100, typed: "\u{F70B}", name: "f8"), Key(code: 101, typed: "\u{F70C}", name: "f9"),
        Key(code: 109, typed: "\u{F70D}", name: "f10"), Key(code: 103, typed: "\u{F70E}", name: "f11"),
        Key(code: 111, typed: "\u{F70F}", name: "f12"), Key(code: 105, typed: "\u{F710}", name: "f13"),
        Key(code: 90, typed: "\u{F717}", name: "f20"),
    ]

    @Test func aKeyThatTypesNothingIsRecordedAsMenusHaveIt() throws {
        for key in Self.keys {
            let pressed = try event(key.code, key.typed, [.command, .option])
            let shortcut = try #require(Shortcut(pressed: pressed), "\(key.name)")
            #expect(shortcut.text == "alt+cmd+\(key.name)")
            #expect(shortcut == Shortcut("alt+cmd+\(key.name)") && shortcut.matches(pressed))
        }
    }

    @Test func aRecordedArrowIsNoticedAsTaken() throws {
        let settings = ShortcutSettings()
        let pressed = try #require(Shortcut(pressed: event(126, "\u{F700}", [.command, .option, .shift])))
        let move = try #require(Command.withID("moveTabToNewWindow"))
        #expect(settings.conflicts(of: move, over: pressed).map(\.id) == ["addCursorAbove"])
    }

    @Test func aKeyWithoutANameIsNoShortcut() throws {
        // Clear, on a number pad.
        #expect(try Shortcut(pressed: event(71, "\u{F739}", .command)) == nil)
    }

    @Test func onlyWhatTypesACharacterIsKeptFromTheTextSystem() {
        #expect(["alt+r", "alt+shift+g", "alt+space"].allSatisfy { Shortcut($0)?.typesText == true })
        #expect(["alt+shift+up", "ctrl+alt+i", "alt+cmd+s", "alt+tab"].allSatisfy { Shortcut($0)?.typesText == false })
    }

    @Test func aChangeIsKeptAndSharedWithoutTheRest() async throws {
        // Arrange
        let home = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appending(path: "Settings/shortcuts-apple.json")
        try write(#"{"aLaterCommand": ["cmd+j"], "zoom": ["nonsense", "cmd+j"]}"#, to: file)
        let settings = Settings(home: home)
        let save = try #require(Command.withID("save")), quit = try #require(Command.withID("quit"))
        let zoom = try #require(Command.withID("zoom"))
        #expect(settings.shortcuts.of(zoom).map(\.text) == ["cmd+j"])

        // Act
        try settings.changeShortcuts([(save, [Shortcut("cmd+s"), Shortcut("f2")].compactMap(\.self)), (quit, [])])
        try settings.changeShortcuts([(zoom, nil)])
        await settings.settled()

        // Assert
        let written = try SettingsValues(try Data(contentsOf: file)).settings as? [String: [String]]
        #expect(written == ["aLaterCommand": ["cmd+j"], "save": ["cmd+s", "f2"], "quit": []])
        let again = Settings(home: home).shortcuts
        #expect(again.of(save).map(\.text) == ["cmd+s", "f2"] && again.of(quit).isEmpty)
        #expect(!again.isChanged(zoom) && again.of(zoom) == zoom.standardShortcuts)
    }

    @Test func aFileThatCantBeReadIsLeftAlone() async throws {
        // Arrange
        let home = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appending(path: "Settings/shortcuts-apple.json")
        try write("{ broken", to: file)
        let settings = Settings(home: home)
        let save = try #require(Command.withID("save"))

        // Act
        try settings.changeShortcuts([(save, [])])
        await settings.settled()

        // Assert
        #expect(settings.shortcuts.of(save).isEmpty)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{ broken")
    }

    @Test func aConflictIsOnlyWhereBothWork() throws {
        // Arrange
        var settings = ShortcutSettings()
        let save = try #require(Command.withID("save")), fold = try #require(Command.withID("fold"))
        let zoomOut = try #require(Command.withID("zoomOut"))
        let minus = try #require(Shortcut("cmd+-"))
        #expect(settings.conflicts(of: fold, over: minus).isEmpty)

        // Act
        settings.change(save, to: [minus])

        // Assert
        #expect(settings.conflicts(of: fold, over: minus).map(\.id) == ["save"])
        #expect(Set(settings.conflicts(of: save, over: minus).map(\.id)) == ["fold", "zoomOut"])
        #expect(settings.hasConflict(zoomOut))
        #expect(settings.command(with: minus, in: Command.Focus(place: .editor))?.id == "fold")
        #expect(settings.command(with: minus, in: .tree)?.id == "save")
        let list = ShortcutList(settings, typed: "", pressed: nil, filter: .conflicts)
        #expect(Set(list.sections.flatMap(\.commands).map(\.id)) == ["save", "fold", "zoomOut"])
    }

    @Test func twoCommandsShareAShortcutWhenNoLanguageHasBoth() throws {
        // Arrange
        func command(_ id: String, _ languages: Command.Languages?) -> Command {
            Command(
                id: id, title: id, action: #selector(NSText.copy(_:)), menus: [], place: .editor, languages: languages
            )
        }
        let markdowns = command("a", .only("markdown")), others = command("b", .allBut("markdown"))
        let phps = command("c", .only("php")), everyones = command("d", nil)

        // Act and assert
        #expect(!markdowns.canMeet(others) && !others.canMeet(markdowns) && !markdowns.canMeet(phps))
        #expect(phps.canMeet(others) && others.canMeet(phps) && markdowns.canMeet(markdowns) && others.canMeet(others))
        #expect([markdowns, others, phps].allSatisfy { everyones.canMeet($0) && $0.canMeet(everyones) })
        for (language, expected) in [("markdown", "a"), ("swift", "b"), ("", "b")] {
            let focus = Command.Focus(place: .editor, language: language)
            #expect(ShortcutSettings.command(among: [others, markdowns], in: focus)?.id == expected)
        }
        #expect(ShortcutSettings.command(among: [others, markdowns], in: .tree) == nil)
    }

    @Test func aFormatsShortcutIsInTheWayOfWhatWorksEverywhere() throws {
        // Arrange
        var settings = ShortcutSettings()
        let bold = try #require(Command.withID("format.bold")), save = try #require(Command.withID("save"))
        let shortcut = try #require(Shortcut("cmd+b"))
        #expect(bold.languages == .only("markdown") && !settings.hasConflict(bold))

        // Act
        settings.change(save, to: [shortcut])

        // Assert
        #expect(settings.conflicts(of: save, over: shortcut).map(\.id) == ["format.bold"])
        #expect(settings.command(with: shortcut, in: .init(place: .editor, language: "markdown"))?.id == "format.bold")
        #expect(settings.command(with: shortcut, in: .init(place: .editor, language: "php"))?.id == "save")
    }

    @Test func shortcutsAreFoundByNameAndByKeys() {
        let settings = ShortcutSettings()
        func found(_ typed: String, _ pressed: String? = nil) -> [String] {
            ShortcutList(settings, typed: typed, pressed: pressed.flatMap { Shortcut($0) }, filter: .all)
                .sections.flatMap(\.commands).map(\.id)
        }
        #expect(found("palette") == ["showPalette"])
        #expect(found("encoding utf-8 bom") == ["encoding.utf-8-bom", "rereadAs.utf-8-bom"])
        #expect(found("", "cmd+delete") == ["moveToTrash", "removeLines"])
        #expect(ShortcutList(settings, typed: "", pressed: nil, filter: .changed).sections.isEmpty)
    }
}
