#if os(macOS)
import CxxStdlib
import TransomCore

/// What the shortcut settings list: the commands of each menu that fit what's looked for.
struct ShortcutList {
    enum Filter: CaseIterable {
        case all, changed, conflicts
    }

    struct Section: Identifiable {
        let title: String
        let commands: [Command]

        var id: String {
            title
        }
    }

    let sections: [Section]

    init(_ settings: ShortcutSettings, typed: String, pressed: Shortcut?, filter: Filter) {
        let query = transom.NameQuery(std.string(typed))
        sections = Command.menus.compactMap { menu in
            let commands = menu.commands.filter { command in
                let isShown = switch filter {
                case .all: true
                case .changed: settings.isChanged(command)
                case .conflicts: settings.hasConflict(command)
                }
                return isShown && pressed.map { settings.of(command).contains($0) } ?? true
                    && query.match(std.string(command.nameInMenu)).isMatch()
            }
            return commands.isEmpty ? nil : Section(title: menu.title, commands: commands)
        }
    }
}

extension Command {
    /// Its name, after those of the menus it's in within one of the menu bar's.
    var nameInMenu: String {
        (menus.dropFirst() + [title]).joined(separator: ": ")
    }
}
#endif
