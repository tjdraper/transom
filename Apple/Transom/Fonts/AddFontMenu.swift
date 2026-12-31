#if os(macOS)
import AppKit
import SwiftUI

/// A button with every monospaced font that isn't in the list yet, each shown in itself, which a SwiftUI menu can't do.
struct AddFontButton: NSViewRepresentable {
    func makeNSView(context _: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.setContentHuggingPriority(.required, for: .horizontal)
        let menu = NSMenu()
        menu.delegate = AddFontMenu.shared
        button.menu = menu
        AddFontMenu.shared.menuNeedsUpdate(menu)
        return button
    }

    func updateNSView(_: NSPopUpButton, context _: Context) {
        // The menu fills itself when it opens.
    }
}

private final class AddFontMenu: NSObject, NSMenuDelegate {
    static let shared = AddFontMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // A pull-down button shows its first item as its own title.
        menu.addItem(NSMenuItem(title: String(localized: "Add Font"), action: nil, keyEquivalent: ""))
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
        if menu.items.count == 1 {
            menu.addItem(NSMenuItem(title: String(localized: "No Other Fonts"), action: nil, keyEquivalent: ""))
        }
    }

    /// It goes first, since it was asked for to be seen.
    @objc private func add(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else {
            return
        }
        SettingsAlert.showIfNeeded(for: .settings) {
            try Settings.shared.changeDisplay { $0.fonts.chosen.insert(FontSettings.Choice(name: name), at: 0) }
        }
    }
}
#endif
