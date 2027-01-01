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
        window.representedURL = workspace.runner.isThisMac && !tab.isScratch ? URL(filePath: tab.path) : nil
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

    /// Gives its editor the size of the one its first tab came from, whatever was around that, with the window's
    /// corner as near to `corner` as the screen has room for.
    func placeNewWindow(editorSize: NSSize, at corner: NSPoint, from source: NSWindow) {
        guard let window else {
            return
        }
        let content = NSRect(
            x: 0, y: 0, width: max(editorSize.width, window.contentMinSize.width),
            height: max(editorSize.height + statusBar.fittingSize.height, window.contentMinSize.height)
        )
        let screen = NSScreen.screens.first { $0.frame.contains(corner) } ?? source.screen ?? NSScreen.main
        let size = window.frameRect(forContentRect: content).size
        window.setFrame(Self.frame(of: size, at: corner, in: screen?.visibleFrame ?? source.frame), display: false)
    }

    /// A window in full screen is larger than the part of the screen that others can have.
    static func frame(of size: NSSize, at corner: NSPoint, in room: NSRect) -> NSRect {
        let width = min(size.width, room.width)
        let height = min(size.height, room.height)
        return NSRect(
            x: min(max(corner.x, room.minX), room.maxX - width),
            y: min(max(corner.y - height, room.minY), room.maxY - height), width: width, height: height
        )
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
