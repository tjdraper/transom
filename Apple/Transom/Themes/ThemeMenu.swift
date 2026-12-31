#if os(macOS)
import AppKit

/// View ▸ Theme: a theme for each of the system's appearances, and the files that aren't themes.
final class ThemeMenu: NSObject, NSMenuDelegate {
    static let shared = ThemeMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        Themes.shared.readAgain()
        add(.light, titled: String(localized: "When the Mac Is Light"), to: menu)
        add(.dark, titled: String(localized: "When the Mac Is Dark"), to: menu)
        addProblems(to: menu)
    }

    private func add(_ appearance: ThemeFile.Appearance, titled title: String, to menu: NSMenu) {
        menu.addItem(.sectionHeader(title: title))
        let chosen = Themes.shared.chosen(for: appearance).id
        for theme in Themes.shared.all(for: appearance) {
            let item = NSMenuItem(title: theme.name, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme
            item.state = theme.id == chosen ? .on : .off
            menu.addItem(item)
        }
    }

    private func addProblems(to menu: NSMenu) {
        let problems = Themes.shared.unusable.map { ($0, String(localized: "Can’t be used as a theme")) }
            + Themes.shared.partlyWrong.map { theme in
                ("\(theme.id).json", String(localized: "Not colors: \(theme.wrong.formatted())"))
            }
        if !problems.isEmpty {
            menu.addItem(.separator())
        }
        for (file, problem) in problems {
            let item = NSMenuItem(title: file, action: nil, keyEquivalent: "")
            item.subtitle = problem
            menu.addItem(item)
        }
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let theme = sender.representedObject as? ThemeFile else {
            return
        }
        SettingsAlert.showIfNeeded(for: "settings.json") {
            try Settings.shared.changeDisplay { $0.themes[theme.appearance] = theme.id }
        }
    }
}
#endif
