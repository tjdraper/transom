#if os(macOS)
import AppKit
import Observation
import TransomKit

/// A project with at least one window. It outlives a lost connection, and is opened on the runner again
/// with each new one.
@Observable
final class OpenProject {
    let runner: Runner
    private(set) var project: Project
    @ObservationIgnored let folders: ProjectFolders
    /// Its files with unsaved edits, from any device, open here or not.
    var unsaved: [UnsavedDocument] = [] {
        didSet { onUnsavedChange?() }
    }
    /// Why the runner didn't open it.
    private(set) var failure: RunnerError?
    @ObservationIgnored var onUnsavedChange: (() -> Void)?
    @ObservationIgnored let undoManager = UndoManager()

    init(_ project: Project, on runner: Runner) {
        self.project = project
        self.runner = runner
        folders = ProjectFolders(root: TreeItem(rootPath: project.path, name: project.name), runner: runner)
        runner.follow(with: self)
        if runner.isConnected {
            connected()
        }
    }

    func connected() {
        Task {
            do {
                let opened: OpenedProject = try await runner.client.request(
                    "projects/open", ProjectReference(id: project.id)
                )
                project = opened.project
                unsaved = opened.unsaved
                failure = nil
                folders.connected()
            } catch let refusal as RunnerError {
                failure = refusal
            } catch {
                // The connection was lost again, and the next one opens it.
                return
            }
        }
    }

    func close() {
        Task {
            // Without a connection, the runner has already stopped watching it.
            let _: Nothing? = try? await runner.client.request("projects/close", ProjectReference(id: project.id))
        }
    }
}
#endif
