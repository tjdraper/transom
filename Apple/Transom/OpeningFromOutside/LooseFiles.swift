#if os(macOS)
import AppKit
import TransomKit

/// A runner's files that are open without their project, or that are in none.
final class LooseFiles: Workspace {
    override init(on runner: Runner) {
        super.init(on: runner)
        if runner.isConnected {
            connected()
        }
    }

    /// The runner tells of changes to the list by itself, and only what it had before has to be asked for.
    override func connected() {
        Task {
            if let listed = try? await runner.client.looseUnsaved() {
                unsaved = listed.filter { !$0.isScratch }
            }
        }
    }
}

extension ProjectWindows {
    /// Shows a file without a project, in the tab it has already, or in a tab or a window as "Prefer tabs when
    /// opening documents" in System Settings has it.
    @discardableResult
    func openLoose(_ path: String, on runner: Runner, goingTo place: EditorPosition.Place? = nil) -> FileTab {
        let loose = looseFiles(on: runner)
        let controllers = windows(of: loose)
        for controller in controllers {
            if let part = controller.area.parts.first(where: { $0.tab(showing: path) != nil }) {
                controller.window?.makeKeyAndOrderFront(nil)
                controller.area.activate(part)
                return controller.area.open(path, goingTo: place)
            }
        }
        let front = NSApp.orderedWindows.lazy.compactMap { $0.windowController as? FileWindowController }
            .first { $0.workspace === loose }
        if let front, ProjectPlacement.asPreferred.isTab(beside: front.window) {
            front.window?.makeKeyAndOrderFront(nil)
            return front.area.open(path, goingTo: place)
        }
        let controller = addFileWindow(to: loose)
        controller.placeNewWindow(near: front?.window)
        let tab = controller.area.open(path, goingTo: place)
        controller.window?.makeKeyAndOrderFront(nil)
        tab.focus()
        return tab
    }
}
#endif
