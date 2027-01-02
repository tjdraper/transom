#if os(macOS)
import AppKit
import SwiftUI

/// The app's Settings window, with a tab for each kind of setting.
final class SettingsWindow {
    enum Pane: String, CaseIterable {
        case general, editor, themes, fonts, markdown, shortcuts, runner
    }

    private let runners: Runners
    private let updater: AppUpdater
    private let tabs = NSTabViewController()
    private var window: NSWindow?

    init(runners: Runners, updater: AppUpdater) {
        self.runners = runners
        self.updater = updater
    }

    /// Shows the pane it's asked for, or the one that was in front last.
    func show(_ pane: Pane? = nil) {
        let window = window ?? makeWindow()
        self.window = window
        if let index = pane.flatMap(Pane.allCases.firstIndex) {
            tabs.selectedTabViewItemIndex = index
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        tabs.tabStyle = .toolbar
        for pane in Pane.allCases {
            tabs.addTabViewItem(tab(for: pane))
        }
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

    private func tab(for pane: Pane) -> NSTabViewItem {
        switch pane {
        case .general: tab(String(localized: "General"), symbol: "gearshape", GeneralSettingsView(updater: updater))
        case .editor: tab(String(localized: "Editor"), symbol: "text.alignleft", EditorSettingsView())
        case .themes: tab(String(localized: "Themes"), symbol: "paintpalette", ThemeSettingsView())
        case .fonts: tab(String(localized: "Fonts"), symbol: "textformat", FontSettingsView())
        case .markdown: tab(String(localized: "Markdown"), symbol: "doc.richtext", MarkdownSettingsView())
        case .shortcuts: tab(String(localized: "Shortcuts"), symbol: "keyboard", ShortcutsView())
        case .runner:
            tab(String(localized: "Runner"), symbol: "server.rack", RunnerSettingsView(runner: runners.thisMac))
        }
    }

    private func tab(_ title: String, symbol: String, _ view: some View) -> NSTabViewItem {
        let content = NSHostingController(rootView: view)
        // The size is the window's to choose, the same for every tab.
        content.sizingOptions = []
        // The window takes its title from the tab in front.
        content.title = title
        let item = NSTabViewItem(viewController: content)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }
}
#endif
