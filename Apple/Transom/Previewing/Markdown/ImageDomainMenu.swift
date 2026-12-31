#if os(macOS)
import AppKit

/// View ▸ Preview ▸ Always Load Images From: the servers that the images in front are on, and a check beside those
/// that need no click.
final class ImageDomainMenu: NSObject, NSMenuDelegate {
    static let shared = ImageDomainMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let window = NSApp.mainWindow?.windowController as? EditorWindowController
        let hosts = (window?.front?.preview as? MarkdownFilePreview)?.imageHosts ?? []
        for host in hosts {
            menu.addItem(item(for: host, titled: host))
        }
        if hosts.isEmpty {
            menu.addItem(NSMenuItem(
                title: String(localized: "No Images from the Internet Here"), action: nil, keyEquivalent: ""
            ))
        }
    }

    /// For the menu of a right click on an image.
    func item(for host: String) -> NSMenuItem {
        item(for: host, titled: String(localized: "Always Load Images from \(host)"))
    }

    private func item(for host: String, titled title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(toggle(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = host
        let domains = Settings.shared.display.preview.imageDomains
        item.state = domains.allows(host) ? .on : .off
        return item
    }

    @objc private func toggle(_ sender: NSMenuItem) {
        guard let host = sender.representedObject as? String else {
            return
        }
        guard Settings.shared.display.preview.imageDomains.allows(host) else {
            change { $0.add(host) }
            return
        }
        // It can be in the list only by a domain that it's inside of, which may let in others too.
        change { domains in
            for name in domains.names where ImageDomains([name]).allows(host) {
                domains.remove(name)
            }
        }
    }

    private func change(_ change: (inout ImageDomains) -> Void) {
        SettingsAlert.showIfNeeded(for: .settings) {
            try Settings.shared.changeDisplay { change(&$0.preview.imageDomains) }
        }
    }
}
#endif
