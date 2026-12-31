#if os(macOS)
import AppKit

/// View ▸ Font ▸ Fonts in Order: each font that was added, which one is in use, and the files that aren't fonts.
/// C14's Settings window takes its place.
final class ChosenFontsMenu: NSObject, NSMenuDelegate {
    static let shared = ChosenFontsMenu()

    private enum Move: Int {
        case earlier, later, out
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        FontLibrary.shared.readAgain()
        let fonts = Settings.shared.display.fonts
        let inUse = fonts.indexInUse
        for (index, choice) in fonts.chosen.enumerated() {
            let name = choice.name ?? ""
            let family = FontLibrary.shared.family(name)
            let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            item.state = index == inUse ? .on : .off
            item.subtitle = family == nil ? String(localized: "Not on this Mac") : choice.summary
            item.submenu = moves(of: index, among: fonts.chosen.count)
            menu.addItem(item)
        }
        // With no action it's dimmed, which says that it can't be moved.
        let system = NSMenuItem(title: String(localized: "System Font (SF Mono)"), action: nil, keyEquivalent: "")
        system.state = inUse == nil ? .on : .off
        system.subtitle = fonts.system.summary
        menu.addItem(system)
        addProblems(to: menu)
    }

    private func addProblems(to menu: NSMenu) {
        let problems = FontLibrary.shared.problems
        guard !problems.isEmpty else {
            return
        }
        menu.addItem(.separator())
        for (file, problem) in problems {
            let item = NSMenuItem(title: file, action: nil, keyEquivalent: "")
            item.subtitle = switch problem {
            case .notAFont: String(localized: "Not a font, or damaged")
            case .notMonospaced: String(localized: "Not a monospaced font")
            }
            menu.addItem(item)
        }
    }

    private func moves(of index: Int, among count: Int) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ move: Move, isPossible: Bool = true) {
            let item = NSMenuItem(title: title, action: #selector(moveFont(_:)), keyEquivalent: "")
            item.target = self
            item.tag = move.rawValue
            item.representedObject = index
            item.isEnabled = isPossible
            menu.addItem(item)
        }
        add(String(localized: "Move Up"), .earlier, isPossible: index > 0)
        add(String(localized: "Move Down"), .later, isPossible: index < count - 1)
        add(String(localized: "Remove from List"), .out)
        return menu
    }

    @objc private func moveFont(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int, let move = Move(rawValue: sender.tag) else {
            return
        }
        change { fonts in
            guard fonts.indices.contains(index) else {
                return
            }
            let font = fonts.remove(at: index)
            switch move {
            case .earlier: fonts.insert(font, at: max(index - 1, 0))
            case .later: fonts.insert(font, at: min(index + 1, fonts.count))
            case .out: break
            }
        }
    }

    fileprivate func change(_ change: (inout [FontSettings.Choice]) -> Void) {
        SettingsAlert.showIfNeeded(for: "settings.json") {
            try Settings.shared.changeDisplay { change(&$0.fonts.chosen) }
        }
    }
}

/// View ▸ Font ▸ Add Font: every monospaced font that isn't in the list yet, each shown in itself.
final class AddFontMenu: NSObject, NSMenuDelegate {
    static let shared = AddFontMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        FontLibrary.shared.readAgain()
        let chosen = Set(Settings.shared.display.fonts.chosen.compactMap { $0.name?.lowercased() })
        for family in FontLibrary.shared.all() {
            guard let name = family.name, !chosen.contains(name.lowercased()) else {
                continue
            }
            let item = NSMenuItem(title: name, action: #selector(add(_:)), keyEquivalent: "")
            if let font = family.font(size: NSFont.systemFontSize) {
                item.attributedTitle = NSAttributedString(string: name, attributes: [.font: font as NSFont])
            }
            item.target = self
            item.representedObject = name
            menu.addItem(item)
        }
        if menu.items.isEmpty {
            menu.addItem(NSMenuItem(title: String(localized: "No Other Fonts"), action: nil, keyEquivalent: ""))
        }
    }

    /// It goes first, since it was asked for to be seen.
    @objc private func add(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String {
            ChosenFontsMenu.shared.change { $0.insert(FontSettings.Choice(name: name), at: 0) }
        }
    }
}

private extension FontSettings.Choice {
    var summary: String {
        let spacing = Double(lineSpacing).formatted(.number.precision(.fractionLength(1 ... 2)))
        return String(localized: "\(Double(size).formatted()) pt, \(spacing) line spacing")
    }
}
#endif
