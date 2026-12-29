#if os(macOS)
import AppKit
import TransomKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    let runners = Runners()
    private lazy var projects = ProjectsWindow(runners: runners)
    private lazy var runnersWindow = RunnersWindow(runners: runners)
    private lazy var recentProjects = RecentProjectsMenu(runners: runners)

    func applicationWillFinishLaunching(_: Notification) {
        MainMenu.install(recentProjects: recentProjects)
    }

    func applicationDidFinishLaunching(_: Notification) {
        // Restored windows are here by now.
        if ProjectWindows.shared.isEmpty {
            projects.show()
        }
        Task { ProjectWindows.shared.finishRestoring() }
    }

    func applicationDidBecomeActive(_: Notification) {
        runners.retryAll()
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            projects.show()
        }
        return true
    }

    func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        for tab in ProjectWindows.shared.allTabs {
            tab.file?.commitComposing()
        }
        Task {
            await runners.settle()
            application.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc func showProjects(_: Any?) {
        projects.show()
    }

    @objc func openFolder(_: Any?) {
        let project = NSApp.mainWindow?.windowController as? TabWindowController
        projects.chooseFolder(on: project?.project.runner ?? runners.thisMac)
    }

    @objc func showRunners(_: Any?) {
        runnersWindow.show()
    }

    /// For a window that isn't a project's. A project's tab closes itself.
    @objc func closeTab(_: Any?) {
        NSApp.keyWindow?.performClose(nil)
    }

    /// Closes every tab of the window in front, or a window that has none.
    @objc func closeWindow(_: Any?) {
        guard let window = NSApp.keyWindow else {
            return
        }
        for tab in window.tabbedWindows ?? [window] {
            tab.performClose(nil)
        }
    }

    @objc func toggleFollowingOpenFile(_: Any?) {
        ProjectWindows.shared.followsOpenFile.toggle()
        if let tab = NSApp.mainWindow?.windowController as? TabWindowController {
            ProjectWindows.shared.follow(tab)
        }
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleFollowingOpenFile(_:)):
            item.state = ProjectWindows.shared.followsOpenFile ? .on : .off
            return true
        case #selector(closeWindow(_:)), #selector(closeTab(_:)):
            return NSApp.keyWindow != nil
        default:
            return true
        }
    }
}
#endif
