#if os(macOS)
import AppKit
import TransomKit

/// Brings windows back after a relaunch. macOS keeps each window's place and which projects are tabs of
/// one another, and follows "Close windows when quitting an application" in System Settings. A window
/// records the rest.
final class WindowRestoration: NSObject, NSWindowRestoration {
    static let project = NSUserInterfaceItemIdentifier("project")
    static let file = NSUserInterfaceItemIdentifier("file")

    static func restoreWindow(
        withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder,
        completionHandler: @escaping (NSWindow?, (any Error)?) -> Void
    ) {
        let window = identifier == file ? restoreFileWindow(from: state) : restoreProjectWindow(from: state)
        completionHandler(window, window == nil ? CocoaError(.coderReadCorrupt) : nil)
    }

    private static func restoreProjectWindow(from state: NSCoder) -> NSWindow? {
        guard let record = ProjectWindowRecord(from: state), let project = restoredProject(record.project),
              ProjectWindows.shared.window(of: project) == nil else {
            return nil
        }
        let controller = ProjectWindows.shared.addWindow(to: project, tree: record.tree)
        controller.area.restore(record.area)
        controller.wasInFront = record.isInFront
        return controller.window
    }

    private static func restoreFileWindow(from state: NSCoder) -> NSWindow? {
        guard let record = FileWindowRecord(from: state), let workspace = restoredWorkspace(of: record) else {
            return nil
        }
        let controller = ProjectWindows.shared.addFileWindow(to: workspace)
        controller.area.restore(record.area)
        return controller.window
    }

    private static func restoredWorkspace(of record: FileWindowRecord) -> Workspace? {
        if let project = record.project {
            return restoredProject(project)
        }
        return record.runnerID.flatMap(runner(withID:)).map(ProjectWindows.shared.looseFiles(on:))
    }

    private static func runner(withID id: String) -> Runner? {
        (NSApp.delegate as? AppDelegate)?.runners.runner(withID: id)
    }

    private static func restoredProject(_ record: ProjectRecord) -> OpenProject? {
        guard let runner = runner(withID: record.runnerID) else {
            return nil
        }
        let project = ProjectWindows.shared.openProject(
            Project(id: record.id, path: record.path, name: record.name), on: runner
        )
        project.isComingBack = true
        return project
    }
}

/// Which project a window belongs to.
struct ProjectRecord: Codable, Equatable {
    var runnerID: String
    var id: String
    var path: String
    var name: String
}

extension ProjectRecord {
    init(_ project: OpenProject) {
        self.init(
            runnerID: project.runner.id, id: project.project.id, path: project.project.path,
            name: project.project.name
        )
    }
}

/// What a window needs to come back, apart from what macOS keeps.
nonisolated protocol WindowRecord: Codable {
    static var key: String { get }
}

nonisolated extension WindowRecord {
    func encode(into state: NSCoder) {
        if let data = try? JSONEncoder().encode(self) {
            state.encode(data as NSData, forKey: Self.key)
        }
    }

    init?(from state: NSCoder) {
        guard let data = state.decodeObject(of: NSData.self, forKey: Self.key),
              let record = try? JSONDecoder().decode(Self.self, from: data as Data) else {
            return nil
        }
        self = record
    }
}

struct ProjectWindowRecord: WindowRecord, Equatable {
    static let key = "TransomProjectWindow"

    var project: ProjectRecord
    var tree: TreeState
    var area: EditorAreaRecord
    var isInFront = false
}

struct FileWindowRecord: WindowRecord, Equatable {
    static let key = "TransomFileWindow"

    /// Nil for files in no project.
    var project: ProjectRecord?
    var runnerID: String?
    var area: EditorAreaRecord
}
#endif
