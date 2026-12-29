#if os(macOS)
import AppKit
import TransomKit

/// Brings tabs back after a relaunch. macOS keeps each window's place and which tabs go together, and
/// follows "Close windows when quitting an application" in System Settings. A tab records the rest.
final class ProjectWindowRestoration: NSObject, NSWindowRestoration {
    static func restoreWindow(
        withIdentifier _: NSUserInterfaceItemIdentifier, state: NSCoder,
        completionHandler: @escaping (NSWindow?, (any Error)?) -> Void
    ) {
        guard let record = TabRecord(from: state), let delegate = NSApp.delegate as? AppDelegate,
              let runner = delegate.runners.runner(withID: record.runnerID) else {
            completionHandler(nil, CocoaError(.coderReadCorrupt))
            return
        }
        let saved = Project(id: record.projectID, path: record.projectPath, name: record.projectName)
        let project = ProjectWindows.shared.openProject(saved, on: runner)
        let tab = ProjectWindows.shared.addTab(to: project)
        tab.restoredTree = record.tree
        if let path = record.path {
            tab.show(path, at: record.position)
        }
        tab.isPinned = record.isPinned
        tab.wasInFront = record.isInFront
        completionHandler(tab.window, nil)
    }
}

/// What a tab needs to come back, apart from what macOS keeps.
struct TabRecord: Codable, Equatable {
    private static let key = "TransomTab"

    let runnerID: String
    let projectID: String
    let projectPath: String
    let projectName: String
    var path: String?
    var position: EditorPosition?
    var isPinned = false
    var isInFront = false
    /// Only in the tab that was in front.
    var tree: TreeState?

    func encode(into state: NSCoder) {
        if let data = try? JSONEncoder().encode(self) {
            state.encode(data as NSData, forKey: Self.key)
        }
    }
}

extension TabRecord {
    init?(from state: NSCoder) {
        guard let data = state.decodeObject(of: NSData.self, forKey: Self.key),
              let record = try? JSONDecoder().decode(TabRecord.self, from: data as Data) else {
            return nil
        }
        self = record
    }
}

extension TabWindowController {
    func window(_: NSWindow, willEncodeRestorableState state: NSCoder) {
        TabRecord(
            runnerID: project.runner.id, projectID: project.project.id, projectPath: project.project.path,
            projectName: project.project.name, path: path, position: position, isPinned: isPinned,
            isInFront: isInFront,
            tree: split.pane?.state ?? restoredTree
        )
        .encode(into: state)
    }
}
#endif
