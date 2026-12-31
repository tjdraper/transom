#if os(macOS)
import AppKit

/// A panel over the window it was opened from, with a field that has the keyboard. It closes once anything else
/// has it.
final class PalettePanel: NSObject, NSWindowDelegate {
    private static let size = NSSize(width: 620, height: 420)

    private let title: String
    private var panel: NSPanel?
    // A responder doesn't hold on to the next one.
    private var commands: NSResponder?
    private(set) weak var window: NSWindow?

    init(title: String) {
        self.title = title
    }

    var isOpen: Bool {
        panel != nil
    }

    /// `commands` gets the menu's commands before the window does, while the panel is open.
    func show(_ content: NSViewController, commands: NSResponder? = nil) {
        window = NSApp.keyWindow
        let panel = makePanel(content)
        panel.nextResponder = commands
        self.commands = commands
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel(_ content: NSViewController) -> NSPanel {
        let panel = NSPanel(contentViewController: content)
        panel.styleMask = [.titled, .fullSizeContentView, .nonactivatingPanel]
        panel.title = title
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

    func close() {
        guard let panel else {
            return
        }
        self.panel = nil
        commands = nil
        panel.nextResponder = nil
        panel.delegate = nil
        let hadKeyboard = panel.isKeyWindow
        panel.orderOut(nil)
        if hadKeyboard {
            window?.makeKey()
        }
    }

    func windowDidResignKey(_: Notification) {
        close()
    }
}
#endif
