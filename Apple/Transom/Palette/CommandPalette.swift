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
final class CommandPalette: NSObject, NSWindowDelegate {
    private static let size = NSSize(width: 620, height: 420)

    private var panel: NSPanel?
    private weak var window: NSWindow?

    func toggle() {
        if panel != nil {
            close()
        } else {
            show()
        }
    }

    private func show() {
        window = NSApp.keyWindow
        let recent = RecentCommands(defaults: .standard)
        // While the window still has the keyboard, since that decides what can run.
        MainMenu.update()
        let view = PaletteView(entries: PaletteEntry.current(), recent: recent.ids) { [weak self] command in
            self?.close()
            if let command {
                recent.add(command.id)
                self?.run(command)
            }
        }
        let panel = makePanel(NSHostingController(rootView: view))
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel(_ content: NSViewController) -> NSPanel {
        let panel = NSPanel(contentViewController: content)
        panel.styleMask = [.titled, .fullSizeContentView, .nonactivatingPanel]
        panel.title = String(localized: "Command Palette")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isRestorable = false
        panel.isReleasedWhenClosed = false
        panel.level = .modalPanel
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.setContentSize(Self.size)
        panel.delegate = self
        if let frame = window?.frame ?? NSScreen.main?.visibleFrame {
            // A little under the title bar, where the eye is.
            let top = frame.maxY - min(frame.height * 0.15, 120)
            panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - Self.size.width / 2, y: top))
        }
        return panel
    }

    private func close() {
        guard let panel else {
            return
        }
        self.panel = nil
        panel.delegate = nil
        let hadKeyboard = panel.isKeyWindow
        panel.orderOut(nil)
        if hadKeyboard {
            window?.makeKey()
        }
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

    func windowDidResignKey(_: Notification) {
        close()
    }
}
#endif
