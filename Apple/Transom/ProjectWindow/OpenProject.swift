#if os(macOS)
import AppKit
import Observation
import TransomKit

/// A project with a window. It outlives a lost connection, and is opened on the runner again
/// with each new one.
@Observable
final class OpenProject: Workspace {
    private(set) var project: Project
    @ObservationIgnored let folders: ProjectFolders
    /// Why the runner didn't open it.
    private(set) var failure: RunnerError?
    /// The replacements in many of its files that can be undone, and one that's being made. The last is the latest.
    @ObservationIgnored var replacements: [GroupReplacement] = []
    /// Whether its windows came back after a relaunch, and its runner hasn't answered yet.
    @ObservationIgnored var isComingBack = false

    init(_ project: Project, on runner: Runner) {
        self.project = project
        folders = ProjectFolders(root: TreeItem(rootPath: project.path, name: project.name), runner: runner)
        super.init(on: runner)
        if runner.isConnected {
            connected()
        }
    }

    override var openProject: OpenProject? {
        self
    }

    override var title: String? {
        runner.isThisMac ? project.name : "\(project.name) — \(runner.name)"
    }

    override func shownPath(of path: String) -> String {
        path.relative(to: project.path)
    }

    override func connected() {
        Task {
            do {
                let opened: OpenedProject = try await runner.client.request(
                    "projects/open", ProjectReference(id: project.id)
                )
                project = opened.project
                unsaved = opened.unsaved
                failure = nil
                isComingBack = false
                folders.connected()
                for file in runner.files.all where file.path.isInside(project.path) {
                    file.askAgain()
                }
            } catch let refusal as RunnerError {
                failure = refusal
                if refusal.code == .notFound, isComingBack {
                    isComingBack = false
                    await ProjectWindows.shared.dropIfUnneeded(self)
                }
            } catch {
                // The connection was lost again, and the next one opens it.
                return
            }
        }
    }

    /// The files open here that belong to it: those in its own windows, and any in another project's that
    /// are in its folder too.
    override var openFiles: [OpenFile] {
        runner.files.all.filter { file in
            file.path.isInside(project.path) || file.tabs.contains { $0.workspace === self }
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
