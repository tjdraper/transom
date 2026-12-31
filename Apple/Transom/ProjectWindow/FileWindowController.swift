#if os(macOS)
import AppKit

/// A window with no tree, which has tabs and splits of its own. A project's file tab can be moved out to one,
/// which goes when the project's window does. Files in no project have only these.
final class FileWindowController: EditorWindowController {
    static let firstSize = NSSize(width: 800, height: 640)

    init(workspace: Workspace) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.firstSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true
        )
        // Window tabs are for projects.
        window.tabbingMode = .disallowed
        window.contentMinSize = NSSize(width: 320, height: 200)
        window.identifier = WindowRestoration.file
        super.init(workspace: workspace, window: window)
        window.contentViewController = makeContent()
        window.setContentSize(Self.firstSize)
        showTitle()
    }

    override func showTitle() {
        guard let window else {
            return
        }
        guard let tab = area.front else {
            window.title = workspace.title ?? ""
            window.representedURL = nil
            return
        }
        window.title = [tab.path.lastPathComponent, workspace.title].compactMap(\.self).joined(separator: " — ")
        window.representedURL = workspace.runner.isThisMac ? URL(filePath: tab.path) : nil
    }

    override func showUnsaved() {
        super.showUnsaved()
        window?.isDocumentEdited = area.tabs.contains(where: \.isUnsaved)
    }

    /// Takes the first place of a window that isn't put anywhere by hand.
    func placeNewWindow(near front: NSWindow?) {
        guard let window else {
            return
        }
        window.center()
        if let front {
            window.setFrameTopLeftPoint(front.cascadeTopLeft(from: NSPoint(x: front.frame.minX, y: front.frame.maxY)))
        }
    }

    override func areaEmptied() {
        close()
    }

    override func record(into state: NSCoder) {
        FileWindowRecord(
            project: workspace.openProject.map(ProjectRecord.init), runnerID: workspace.runner.id, area: area.record
        )
        .encode(into: state)
    }

    override func windowWillClose(_ notification: Notification) {
        super.windowWillClose(notification)
        ProjectWindows.shared.closed(self)
    }
}
#endif
