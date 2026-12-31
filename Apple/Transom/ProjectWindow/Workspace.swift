#if os(macOS)
import Foundation
import Observation
import TransomKit

/// What the files in a window belong to: a project, or only their runner, for those in no project. Every tab
/// of a window is of the same one.
@Observable
class Workspace {
    let runner: Runner
    /// The files being copied into it and out of it.
    let copies = FileCopies()
    /// Its files with unsaved edits, from any device, open here or not.
    var unsaved: [UnsavedDocument] = [] {
        didSet { onUnsavedChange?() }
    }
    @ObservationIgnored var onUnsavedChange: (() -> Void)?
    @ObservationIgnored var recentFiles = RecentFiles()
    @ObservationIgnored let undoManager = UndoManager()

    init(on runner: Runner) {
        self.runner = runner
        runner.follow(with: self)
    }

    /// The project, unless its files are in none.
    var openProject: OpenProject? {
        nil
    }

    /// Which of the runner's lists of unsaved files is its own. Nil is the one for files in no project.
    var projectID: String? {
        openProject?.project.id
    }

    /// Its name, with its runner's when that isn't this Mac.
    var title: String? {
        runner.isThisMac ? nil : runner.name
    }

    /// The files open here that belong to it.
    var openFiles: [OpenFile] {
        runner.files.all.filter { file in file.tabs.contains { $0.workspace === self } }
    }

    /// What a file is called where there's room for more than its name.
    func shownPath(of path: String) -> String {
        runner.isThisMac ? (path as NSString).abbreviatingWithTildeInPath : path
    }

    func connected() {
        // Each kind asks for its own unsaved files.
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
}
#endif
