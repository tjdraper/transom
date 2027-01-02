#if os(macOS)
import AppKit
import TransomKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    let runners = Runners()
    private let updater = AppUpdater()
    private lazy var projects = ProjectsWindow(runners: runners)
    private lazy var runnersWindow = RunnersWindow(runners: runners)
    private lazy var recentProjects = RecentProjectsMenu(runners: runners)
    private lazy var scratchFiles = ScratchFilesMenu(runners: runners)
    private(set) lazy var outside = OutsideOpening(runners: runners)
    private lazy var palette = CommandPalette()
    private lazy var settingsWindow = SettingsWindow(runners: runners, updater: updater)
    private var fontWatching: Task<Void, Never>?

    func applicationWillFinishLaunching(_: Notification) {
        MainMenu.install(recentProjects: recentProjects, scratchFiles: scratchFiles)
        outside.listen()
        Settings.shared.onDisplayChange = {
            ProjectWindows.shared.displayChanged()
        }
        fontWatching = Task {
            for await _ in NotificationCenter.default.notifications(named: NSFont.fontSetChangedNotification) {
                FontLibrary.shared.forget()
                ProjectWindows.shared.displayChanged()
            }
        }
        Settings.shared.onShortcutsChange = {
            MainMenu.shortcutsChanged()
            ProjectWindows.shared.shortcutsChanged()
        }
        Settings.shared.onFilesChange = {
            FontLibrary.shared.readAgain()
            Themes.shared.readAgain()
            ProjectWindows.shared.displayChanged()
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        // Restored windows are here by now.
        if ProjectWindows.shared.isEmpty, !outside.isExpected {
            projects.show()
        }
        Task {
            ProjectWindows.shared.finishRestoring()
            outside.start()
        }
        updater.start()
    }

    func applicationDidBecomeActive(_: Notification) {
        runners.retryAll()
        // Not every disk or server says when something on it changes.
        Settings.shared.synchronize()
    }

    func applicationDidResignActive(_: Notification) {
        for file in runners.all.flatMap(\.files.all) {
            file.automaticSaving.wentElsewhere()
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows, !outside.isOpening {
            projects.show()
        }
        return true
    }

    /// What's opened in Finder, or dropped on the icon in the Dock.
    func application(_: NSApplication, open urls: [URL]) {
        outside.open(urls)
    }

    func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        let copies = ProjectWindows.shared.projects.map(\.copies).filter(\.isCopying)
        if !copies.isEmpty {
            let alert = StopCopyingAlert.make(String(localized: "Quit Transom, and stop copying files?"))
            guard alert.runModal() == .alertFirstButtonReturn else {
                return .terminateCancel
            }
        }
        let files = runners.all.flatMap(\.files.all)
        for file in files {
            file.commitComposing()
        }
        Task {
            // A command that waits for one goes on with it as it's saved.
            for file in files where file.needsDecision(closing: file.tabs) {
                guard await file.decideUnsaved(over: file.tabs.first?.window) else {
                    application.reply(toApplicationShouldTerminate: false)
                    return
                }
            }
            await AutomaticSaving.finishBeforeQuitting(files)
            for file in files {
                await file.tellCommandsBeforeQuitting()
            }
            for copying in copies {
                await copying.stopped()
            }
            await runners.settle()
            application.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc func showAbout(_: Any?) {
        AboutPanel.show()
    }

    @objc func checkForUpdates(_: Any?) {
        updater.check()
    }

    @objc func showProjects(_: Any?) {
        projects.show()
    }

    @objc func openFolder(_: Any?) {
        let window = NSApp.mainWindow?.windowController as? EditorWindowController
        outside.choose(on: window?.workspace.runner ?? runners.thisMac, over: window?.window)
    }

    @objc func openProjectInTab(_: Any?) {
        projects.show(opening: .tab)
    }

    @objc func openProjectInWindow(_: Any?) {
        projects.show(opening: .window)
    }

    @objc func showPalette(_: Any?) {
        palette.toggle()
    }

    @objc func showSettings(_ sender: Any?) {
        let value = (sender as? NSMenuItem)?.representedObject as? String
        settingsWindow.show(value.flatMap(SettingsWindow.Pane.init))
    }

    func showSettings(at pane: SettingsWindow.Pane) {
        settingsWindow.show(pane)
    }

    @objc func installCommandLineTool(_: Any?) {
        CommandLineTool.shared.install()
    }

    @objc func showRunners(_: Any?) {
        runnersWindow.show()
    }

    /// For a window without files. One with them closes the tab in front.
    @objc func closeTab(_: Any?) {
        NSApp.keyWindow?.performClose(nil)
    }

    /// Closes the window in front, with every project that's a tab of it.
    @objc func closeWindow(_: Any?) {
        guard let window = NSApp.keyWindow else {
            return
        }
        for tab in window.tabbedWindows ?? [window] {
            tab.performClose(nil)
        }
    }

    @objc func toggleFollowingOpenFile(_: Any?) {
        changeDisplay { $0[.followOpenFile].toggle() }
        ProjectWindows.shared.followOpenFiles()
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleFollowingOpenFile(_:)):
            item.state = Settings.shared.display[.followOpenFile] ? .on : .off
            return true
        case #selector(toggleDisplay(_:)), #selector(showInvisibles(_:)):
            item.state = isChosen(item) ? .on : .off
            return true
        case #selector(makeTextLarger(_:)), #selector(makeTextSmaller(_:)), #selector(addLineSpacing(_:)),
             #selector(removeLineSpacing(_:)), #selector(toggleLigatures(_:)):
            return validateFontCommand(item)
        case #selector(installCommandLineTool(_:)):
            return !CommandLineTool.shared.isInstalled
        case #selector(checkForUpdates(_:)):
            return updater.canCheck
        case #selector(closeWindow(_:)):
            return NSApp.keyWindow != nil
        case #selector(closeTab(_:)):
            item.title = String(localized: "Close")
            return NSApp.keyWindow != nil
        default:
            return true
        }
    }
}
#endif
