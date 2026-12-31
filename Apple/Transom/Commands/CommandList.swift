#if os(macOS)
import CxxStdlib
import Foundation
import TransomCore

/// A menu as the list has it, with a line between its groups.
struct CommandMenu {
    enum Entry {
        case command(Command)
        case submenu(CommandMenu)
    }

    let id: String
    let title: String
    let groups: [[Entry]]

    var commands: [Command] {
        groups.flatMap(\.self).flatMap { entry in
            switch entry {
            case let .command(command): [command]
            case let .submenu(menu): menu.commands
            }
        }
    }

    func submenu(_ id: String) -> CommandMenu? {
        for case let .submenu(menu) in groups.flatMap(\.self) {
            if let found = menu.id == id ? menu : menu.submenu(id) {
                return found
            }
        }
        return nil
    }
}

extension Command {
    /// The menu bar, from the list that the Linux app reads too. `Commands/README.md` says what's in it.
    static let menus: [CommandMenu] = {
        do {
            guard let url = Bundle.main.url(forResource: "commands", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try CommandListReading.menus(from: Data(contentsOf: url))
        } catch {
            fatalError("The app came without its list of commands: \(error)")
        }
    }()

    /// Every command, in the order the menus show them.
    static let all = menus.flatMap(\.commands)

    /// The value of the command that shows the last tab, whichever number it is.
    static let lastTab = "last"

    /// The command for a tab by its place, if there is one. The last tab has its own once the numbers run out.
    static func showingFileTab(at index: Int, of count: Int) -> Command? {
        withID("fileTab.\(index + 1)") ?? (index == count - 1 ? withID("fileTab.\(lastTab)") : nil)
    }
}

/// The file with the list.
private struct ListedMenus: Decodable {
    /// A menu, a menu inside one, or a command.
    struct Entry: Decodable {
        // swiftlint:disable:next nesting
        private enum CodingKeys: String, CodingKey {
            case id, submenu, title, groups, value, each, apple, language, notLanguage
            case place = "where"
            case contextMenus = "in"
        }

        let id: String?
        let submenu: String?
        let title: String?
        let groups: [[Entry]]?
        let value: String?
        let each: EachOf?
        let place: Command.Place?
        let language: String?
        let notLanguage: String?
        let apple: [String]?
        let contextMenus: Set<Command.ContextMenu>?
    }

    let menus: [Entry]
}

/// What one entry in the file can stand for many of.
private enum EachOf: String, Decodable {
    case language, encoding, lineEnding

    var all: [(value: String, title: String)] {
        switch self {
        case .language: transom.Language.all.map { (String($0.id()), $0.title) }
        case .encoding: EncodingName.allCases.map { ($0.rawValue, $0.title) }
        case .lineEnding: LineEndingName.allCases.map { ($0.rawValue, $0.longTitle) }
        }
    }
}

/// Makes the menus from the file.
private struct CommandListReading {
    private var groupCount = 0

    static func menus(from data: Data) throws -> [CommandMenu] {
        var reading = CommandListReading()
        return try JSONDecoder().decode(ListedMenus.self, from: data).menus.map { try reading.menu($0, in: []) }
    }

    private mutating func menu(_ listed: ListedMenus.Entry, in outer: [String]) throws -> CommandMenu {
        let title = try title(of: listed)
        let groups = try (listed.groups ?? []).map { entries in
            groupCount += 1
            let group = groupCount
            return try entries.flatMap { try self.entries(for: $0, in: outer + [title], group) }
        }
        return CommandMenu(id: listed.submenu ?? listed.id ?? "", title: title, groups: groups)
    }

    private mutating func entries(
        for listed: ListedMenus.Entry, in menus: [String], _ group: Int
    ) throws -> [CommandMenu.Entry] {
        if listed.submenu != nil {
            return [.submenu(try menu(listed, in: menus))]
        }
        var command = try command(listed, in: menus)
        command.group = group
        guard let kind = listed.each else {
            command.title = try title(of: listed)
            return [.command(command)]
        }
        return kind.all.map { value, title in
            var choice = command
            choice.id += ".\(value)"
            choice.title = title
            choice.value = value
            return .command(choice)
        }
    }

    private func command(_ listed: ListedMenus.Entry, in menus: [String]) throws -> Command {
        guard let id = listed.id, let action = CommandActions.action(of: id) else {
            throw Wrong(what: "nothing is done for \(listed.id ?? "a command with no ID")")
        }
        for language in [listed.language, listed.notLanguage].compactMap(\.self)
            where String(transom.Language.withId(std.string(language)).id()) != language {
            throw Wrong(what: "\(language) isn't a language")
        }
        let shortcuts = try (listed.apple ?? []).map { text in
            guard let shortcut = Shortcut(text) else {
                throw Wrong(what: "\(text) isn't a shortcut")
            }
            return shortcut
        }
        return Command(
            id: id, title: "", action: action, menus: menus, value: listed.value, place: listed.place,
            languages: listed.language.map { .only($0) } ?? listed.notLanguage.map { .allBut($0) },
            standardShortcuts: shortcuts, contextMenus: listed.contextMenus ?? []
        )
    }

    private func title(of listed: ListedMenus.Entry) throws -> String {
        guard let title = listed.title else {
            throw Wrong(what: "\(listed.id ?? listed.submenu ?? "something") has no title")
        }
        return String(localized: String.LocalizationValue(title))
    }

    private struct Wrong: Error {
        let what: String
    }
}
#endif
