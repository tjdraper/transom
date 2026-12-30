#if os(macOS)
import Foundation
import TransomKit

/// Shows a project's folders in a window.
protocol FolderDisplay: AnyObject {
    /// Called once `folder.children` has changed from `before`.
    func folderChanged(_ folder: TreeItem, from before: [TreeItem])
    func isExpanded(_ folder: TreeItem) -> Bool
}

/// A project's folders as its runner last listed them. The runner says when one that's open in a tree
/// changes, and nothing is asked about the others.
final class ProjectFolders {
    let root: TreeItem
    private let runner: Runner
    private var followed: [String: TreeItem] = [:]
    private var listing: [String: Task<Void, Never>] = [:]
    private let displays = NSHashTable<AnyObject>.weakObjects()

    init(root: TreeItem, runner: Runner) {
        self.root = root
        self.runner = runner
    }

    func add(_ display: any FolderDisplay) {
        displays.add(display)
    }

    /// Lists a folder, and goes on following it.
    func follow(_ folder: TreeItem) async {
        followed[folder.path] = folder
        await list(folder)
    }

    /// Stops following a folder once no tree has it open. What was listed stays, so opening it again
    /// shows it at once.
    func unfollow(_ folder: TreeItem) {
        let isShown = displays.allObjects.contains { ($0 as? any FolderDisplay)?.isExpanded(folder) == true }
        guard !isShown, followed.removeValue(forKey: folder.path) != nil else {
            return
        }
        Task {
            // Without a connection there's nothing to stop, since a new one starts with nothing followed.
            let _: Nothing? = try? await runner.client.request("folders/unfollow", PathList(paths: [folder.path]))
        }
    }

    func changed(_ paths: [String]) {
        list(paths.compactMap { followed[$0] })
    }

    func connected() {
        followed[root.path] = root
        list(Array(followed.values))
    }

    /// The item for a path in the project, when it's been listed already.
    func known(at path: String) -> TreeItem? {
        guard path != root.path else {
            return root
        }
        guard path.isInside(root.path) else {
            return nil
        }
        return path.relative(to: root.path).split(separator: "/").reduce(root) { $0?.child(named: $1) }
    }

    /// The item for a path in the project, listing the folders on the way to it.
    func item(at path: String) async -> TreeItem? {
        guard path != root.path else {
            return root
        }
        guard path.isInside(root.path) else {
            return nil
        }
        var item = root
        for name in path.relative(to: root.path).split(separator: "/") {
            var next = item.child(named: name)
            if next == nil {
                // It may have been made since the folder was listed.
                await list(item)
                next = item.child(named: name)
            }
            guard let next else {
                return nil
            }
            item = next
        }
        return item
    }

    private func list(_ folder: TreeItem) async {
        if let listing = listing[folder.path] {
            await listing.value
            return
        }
        let task = Task { await ask(for: [folder]) }
        listing[folder.path] = task
        await task.value
        listing[folder.path] = nil
    }

    private func list(_ folders: [TreeItem]) {
        guard !folders.isEmpty else {
            return
        }
        Task { await ask(for: folders) }
    }

    private func ask(for folders: [TreeItem]) async {
        let request = FolderListRequest(
            folders: folders.map { .init(path: $0.path, revision: $0.children == nil ? nil : $0.revision) },
            follow: true
        )
        // One that's refused, or lost with the connection, is asked for again on the next one.
        guard let list: FolderList = try? await runner.client.request("folders/list", request) else {
            return
        }
        for (folder, listed) in zip(folders, list.folders) {
            let before = folder.children ?? []
            guard folder.take(listed) else {
                continue
            }
            forgetFolders(goneFrom: folder, before: before)
            for display in displays.allObjects {
                (display as? any FolderDisplay)?.folderChanged(folder, from: before)
            }
        }
    }

    private func forgetFolders(goneFrom folder: TreeItem, before: [TreeItem]) {
        let kept = Set((folder.children ?? []).map(ObjectIdentifier.init))
        for gone in before where gone.isFolder && !kept.contains(ObjectIdentifier(gone)) {
            followed = followed.filter { $0.key != gone.path && !$0.key.isInside(gone.path) }
        }
    }
}
#endif
