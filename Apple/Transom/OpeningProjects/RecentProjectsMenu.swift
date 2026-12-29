#if os(macOS)
import AppKit
import TransomKit

/// A project and the runner it's on.
struct RunnerProject: Identifiable {
    let runner: Runner
    let project: Project

    var id: String {
        runner.id + project.id
    }

    /// Its name, with its runner's when that isn't this Mac.
    var title: String {
        runner.isThisMac ? project.name : "\(project.name) — \(runner.name)"
    }

    /// Every runner's projects, the most recently opened first.
    static func recent(on runners: [Runner]) -> [RunnerProject] {
        // The runner writes every time in the same form, in UTC, so they sort as text.
        runners.flatMap { runner in runner.projects.map { RunnerProject(runner: runner, project: $0) } }
            .sorted { $0.project.openedAt > $1.project.openedAt }
    }
}

/// File ▸ Open Recent.
final class RecentProjectsMenu: NSObject, NSMenuDelegate {
    private static let longest = 15

    private let runners: Runners

    init(runners: Runners) {
        self.runners = runners
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for entry in RunnerProject.recent(on: runners.all).prefix(Self.longest) {
            let item = NSMenuItem(title: entry.title, action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry
            item.toolTip = entry.project.path
            menu.addItem(item)
        }
        if menu.items.isEmpty {
            menu.addItem(NSMenuItem(title: String(localized: "No Recent Projects"), action: nil, keyEquivalent: ""))
        }
    }

    @objc private func open(_ sender: NSMenuItem) {
        if let entry = sender.representedObject as? RunnerProject {
            ProjectWindows.shared.show(entry.project, on: entry.runner)
        }
    }
}
#endif
