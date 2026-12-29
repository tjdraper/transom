#if os(macOS)
import AppKit

/// A window a file's tab was moved out to. It has tabs and splits of its own, and no tree, and it goes
/// when its project's window does.
final class FileWindowController: EditorWindowController {
    static let firstSize = NSSize(width: 800, height: 640)

    init(project: OpenProject) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.firstSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true
        )
        // Window tabs are for projects.
        window.tabbingMode = .disallowed
        window.contentMinSize = NSSize(width: 320, height: 200)
        window.identifier = WindowRestoration.file
        super.init(project: project, window: window)
        window.contentViewController = makeContent()
        window.setContentSize(Self.firstSize)
        showTitle()
    }

    override func showTitle() {
        guard let window else {
            return
        }
        guard let tab = area.front else {
            window.title = projectTitle
            window.representedURL = nil
            return
        }
        window.title = "\(tab.path.lastPathComponent) — \(projectTitle)"
        window.representedURL = project.runner.isThisMac ? URL(filePath: tab.path) : nil
    }

    override func showUnsaved() {
        super.showUnsaved()
        window?.isDocumentEdited = area.tabs.contains(where: \.isUnsaved)
    }

    override func areaEmptied() {
        close()
    }

    override func record(into state: NSCoder) {
        FileWindowRecord(project: ProjectRecord(project), area: area.record).encode(into: state)
    }

    override func windowWillClose(_ notification: Notification) {
        super.windowWillClose(notification)
        ProjectWindows.shared.closed(self)
    }
}
#endif
