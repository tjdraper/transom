#if os(macOS)
import AppKit

/// Files and folders dragged over an editor or its tabs from anywhere but its own project's tree.
struct OutsideDrop {
    private let files: IncomingFiles
    private let workspace: Workspace
    private let mask: NSDragOperation

    init?(_ info: any NSDraggingInfo, on workspace: Workspace) {
        if let tree = (info.draggingSource as? FileTreeOutline)?.delegate as? FileTreePane, tree.project === workspace {
            return nil
        }
        let runners = (NSApp.delegate as? AppDelegate)?.runners.all ?? [workspace.runner]
        guard let files = IncomingFiles(on: info.draggingPasteboard, runners: runners), !files.paths.isEmpty else {
            return nil
        }
        self.files = files
        self.workspace = workspace
        mask = info.draggingSourceOperationMask
    }

    var operation: NSDragOperation {
        [.generic, .copy, .link].first(where: mask.contains) ?? []
    }

    private var runner: Runner? {
        switch files.place {
        case .thisMac: (NSApp.delegate as? AppDelegate)?.runners.thisMac
        case let .runner(runner): runner
        }
    }

    /// Whether they'd open in this window, as far as their paths say.
    var belongsHere: Bool {
        guard runner === workspace.runner, files.folders.isDisjoint(with: files.paths) else {
            return false
        }
        return files.paths.allSatisfy { path in
            belongsHere(FileDestination.of(OutsideItem(paths: [path], isFolder: false), on: workspace.runner))
        }
    }

    private func belongsHere(_ destination: FileDestination) -> Bool {
        switch destination {
        case let .project(project, _): project === workspace
        case .loose: workspace.openProject == nil
        }
    }

    /// Opens those that belong in this window where they were dropped, and the others in their own.
    func open(in part: EditorPart, at edge: EditorEdge?, index: Int? = nil) {
        guard let runner else {
            return
        }
        Task {
            var here: [String] = []
            var elsewhere: [OutsideItem] = []
            for path in files.paths {
                // Another computer's disk can't be looked at, but its tree has said what's a folder.
                let item = runner.isThisMac
                    ? await OutsideItem.find(path)
                    : OutsideItem(paths: [path], isFolder: files.folders.contains(path))
                let destination = FileDestination.of(item, on: runner)
                if !item.isFolder, runner === workspace.runner, belongsHere(destination) {
                    here.append(destination.path)
                } else {
                    elsewhere.append(item)
                }
            }
            NSApp.activate()
            if !here.isEmpty {
                part.area?.drop(here, on: part, at: edge, index: index)
            }
            if !elsewhere.isEmpty {
                (NSApp.delegate as? AppDelegate)?.outside.open(elsewhere, on: runner)
            }
        }
    }
}

extension FileDestination {
    var path: String {
        switch self {
        case let .project(_, path), let .loose(path): path
        }
    }
}
#endif
