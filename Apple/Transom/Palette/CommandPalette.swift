#if os(macOS)
import AppKit
import SwiftUI

extension PaletteEntry {
    /// Every command, as the menu bar last had it.
    static func current() -> [PaletteEntry] {
        Command.all.compactMap { command in
            MainMenu.currentItem(for: command).map { item in
                PaletteEntry(command, title: item.title, isEnabled: item.isEnabled, isOn: item.state == .on)
            }
        }
    }
}

/// Runs any command by name, in the window it was opened over.
final class CommandPalette {
    private let panel = PalettePanel(title: String(localized: "Command Palette"))

    func toggle() {
        if panel.isOpen {
            panel.close()
        } else {
            show()
        }
    }

    private func show() {
        let recent = RecentCommands(defaults: .standard)
        // While the window still has the keyboard, since that decides what can run.
        MainMenu.update()
        let view = PaletteView(entries: PaletteEntry.current(), recent: recent.ids) { [weak self] command in
            self?.panel.close()
            if let command {
                recent.add(command.id)
                self?.run(command)
            }
        }
        panel.show(NSHostingController(rootView: view))
    }

    /// Once the window has the keyboard again, so the command reaches what it would from a menu.
    private func run(_ command: Command) {
        Task {
            MainMenu.update()
            guard let item = MainMenu.currentItem(for: command), item.isEnabled,
                  NSApp.sendAction(command.action, to: nil, from: item) else {
                NSSound.beep()
                return
            }
        }
    }
}
#endif
