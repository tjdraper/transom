#if os(macOS)
import AppKit
import SwiftUI

/// The app's Settings window, with a tab for each kind of setting.
final class SettingsWindow {
    private var window: NSWindow?

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(tab(String(localized: "Shortcuts"), symbol: "keyboard", ShortcutsView()))
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .preference
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.setContentSize(NSSize(width: 640, height: 560))
        window.center()
        return window
    }

    private func tab(_ title: String, symbol: String, _ view: some View) -> NSTabViewItem {
        let content = NSHostingController(rootView: view)
        // The window takes its title from the tab in front.
        content.title = title
        let item = NSTabViewItem(viewController: content)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }
}
#endif
