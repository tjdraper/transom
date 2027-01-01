#if os(macOS)
import AppKit

/// File ▸ Scratch Files, which has every one that's kept, open or not.
final class ScratchFilesMenu: NSObject, NSMenuDelegate {
    private struct Entry {
        let runner: Runner
        let path: String
    }

    private let runners: Runners

    init(runners: Runners) {
        self.runners = runners
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for runner in runners.all {
            for path in runner.scratchFiles.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                let name = path.lastPathComponent
                let title = runner.isThisMac ? name : "\(name) — \(runner.name)"
                let item = NSMenuItem(title: title, action: #selector(open(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = Entry(runner: runner, path: path)
                menu.addItem(item)
            }
        }
        if menu.items.isEmpty {
            menu.addItem(NSMenuItem(title: String(localized: "No Scratch Files"), action: nil, keyEquivalent: ""))
        }
    }

    @objc private func open(_ sender: NSMenuItem) {
        if let entry = sender.representedObject as? Entry {
            ScratchFiles.show(entry.path, on: entry.runner)
        }
    }
}
#endif
