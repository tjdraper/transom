#if os(macOS)
import AppKit
import Observation
import TransomKit

/// A project with a window. It outlives a lost connection, and is opened on the runner again
/// with each new one.
@Observable
final class OpenProject {
    let runner: Runner
    private(set) var project: Project
    @ObservationIgnored let folders: ProjectFolders
    /// The files being copied into it and out of it.
    let copies = FileCopies()
    /// Its files with unsaved edits, from any device, open here or not.
    var unsaved: [UnsavedDocument] = [] {
        didSet { onUnsavedChange?() }
    }
    /// Why the runner didn't open it.
    private(set) var failure: RunnerError?
    @ObservationIgnored var onUnsavedChange: (() -> Void)?
    @ObservationIgnored var recentFiles = RecentFiles()
    /// The replacements in many of its files that can be undone, and one that's being made. The last is the latest.
    @ObservationIgnored var replacements: [GroupReplacement] = []
    @ObservationIgnored let undoManager = UndoManager()
    /// Whether its windows came back after a relaunch, and its runner hasn't answered yet.
    @ObservationIgnored var isComingBack = false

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
    var openFiles: [OpenFile] {
        runner.files.all.filter { file in
            file.path.isInside(project.path) || file.tabs.contains { $0.project === self }
        }
    }

    /// Its unsaved files, with what was typed here a moment ago.
    var unsavedPaths: [String] {
        let open = openFiles
        let openPaths = Set(open.map(\.path))
        return open.filter(\.isUnsaved).map(\.path) + unsaved.map(\.path).filter { !openPaths.contains($0) }
    }

    /// Its files whose changes conflict, open here or not.
    var conflictedPaths: [String] {
        let open = openFiles
        let openPaths = Set(open.map(\.path))
        let others = unsaved.filter { $0.conflicts > 0 && !openPaths.contains($0.path) }.map(\.path)
        return (open.filter { $0.settling != nil }.map(\.path) + others).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    var hasUnsaved: Bool {
        !unsavedPaths.isEmpty
    }

    func close() {
        Task {
            // Without a connection, the runner has already stopped watching it.
            let _: Nothing? = try? await runner.client.request("projects/close", ProjectReference(id: project.id))
        }
    }
}
#endif
