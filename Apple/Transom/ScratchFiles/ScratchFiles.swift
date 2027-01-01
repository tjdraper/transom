#if os(macOS)
import AppKit
import TransomKit

/// Makes, shows, and deletes scratch files.
enum ScratchFiles {
    static func make(on runner: Runner, over window: NSWindow?, then open: @escaping (String) -> Void) {
        Task {
            do {
                let path = try await runner.makeScratch()
                // A tab can have come back for one that's gone, and whose name this one has now.
                for file in runner.files.all where file.path == path && !file.hasText {
                    file.tryAgain()
                }
                open(path)
            } catch {
                FailureAlert.show(
                    String(localized: "A scratch file couldn’t be made"), error, on: runner, over: window
                )
            }
        }
    }

    /// Shows one in the tab it has already, or in the window in front, or in one of its own.
    static func show(_ path: String, on runner: Runner) {
        let windows = ProjectWindows.shared
        for controller in windows.workspaces.filter({ $0.runner === runner }).flatMap(windows.windows(of:)) {
            if let part = controller.area.parts.first(where: { $0.tab(showing: path) != nil }) {
                controller.window?.makeKeyAndOrderFront(nil)
                controller.area.activate(part)
                controller.area.open(path)
                return
            }
        }
        if let front = NSApp.mainWindow?.windowController as? EditorWindowController,
           front.workspace.runner === runner {
            front.area.open(path)
        } else {
            windows.openLoose(path, on: runner)
        }
    }

    static func delete(_ file: OpenFile, over window: NSWindow) {
        guard let link = file.link else {
            return
        }
        file.commitComposing()
        let path = file.path
        let runner = file.runner
        Task {
            do {
                try await runner.client.deleteScratch(link)
            } catch {
                // It may have been closed by then, and its text is still with the runner.
                file.tabs.forEach { $0.reopen() }
                show(error, about: path, on: runner, over: window)
                return
            }
            ProjectWindows.shared.forgetClosed(path, on: runner)
            for tab in file.tabs {
                tab.part?.area?.discard(tab)
            }
        }
    }

    private static func show(_ error: any Error, about path: String, on runner: Runner, over window: NSWindow) {
        let title = String(localized: "“\(path.lastPathComponent)” couldn’t be deleted")
        if (error as? RunnerError)?.code == .isOpen {
            let text = String(localized: "It’s open on another device. Close it there first.")
            FailureAlert.show(title, text, over: window)
        } else {
            FailureAlert.show(title, error, on: runner, over: window)
        }
    }
}
#endif
