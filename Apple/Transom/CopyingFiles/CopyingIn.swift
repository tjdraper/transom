#if os(macOS)
import AppKit
import Synchronization
import TransomKit

/// Files on a pasteboard, copied or dragged, that a tree can take.
struct IncomingFiles {
    /// What a tree says of its own files, so another project's tree can take them from their runner.
    struct FromTree: Codable {
        static let thisApp = UUID()

        /// The clipboard is shared with the person's other Macs, whose “this Mac” is another one.
        var app = thisApp
        let runnerID: String
        let path: String
        let isFolder: Bool
    }

    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .transomTreeItem]
        + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    let place: CopyPlace
    let paths: [String]
    /// Those of a tree's that are folders. Nobody has looked yet at what came from anywhere else.
    var folders: Set<String> = []
    var promises: [NSFilePromiseReceiver] = []

    static func areOn(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: types) != nil
    }

    init?(on pasteboard: NSPasteboard, runners: [Runner]) {
        let fromTree = (pasteboard.pasteboardItems ?? [])
            .compactMap { $0.data(forType: .transomTreeItem) }
            .compactMap { try? JSONDecoder().decode(FromTree.self, from: $0) }
            .filter { $0.app == FromTree.thisApp }
        if let first = fromTree.first, let runner = runners.first(where: { $0.id == first.runnerID }) {
            place = .runner(runner)
            // One inside another comes with it.
            let all = fromTree.map(\.path)
            paths = all.filter { path in !all.contains { path.isInside($0) } }
            folders = Set(fromTree.filter(\.isFolder).map(\.path))
            return
        }
        place = .thisMac
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        paths = (urls as? [URL] ?? []).map { url in
            let path = url.path(percentEncoded: false)
            return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
        if paths.isEmpty {
            let found = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self])
            promises = found as? [NSFilePromiseReceiver] ?? []
        }
        if paths.isEmpty, promises.isEmpty {
            return nil
        }
    }
}

extension OpenProject {
    /// Copies files into a folder of the project, which can be undone. Gives where they are now.
    func take(_ files: IncomingFiles, into folder: String, over window: NSWindow?) async -> [String] {
        guard !files.promises.isEmpty else {
            return await take(files.paths, on: files.place, into: folder, over: window)
        }
        let arriving = FileManager.default.temporaryDirectory.appending(path: "transom-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: arriving) }
        do {
            try FileManager.default.createDirectory(at: arriving, withIntermediateDirectories: false)
            let paths = try await PromisedFiles.receive(files.promises, in: arriving)
            return await take(paths, on: .thisMac, into: folder, over: window)
        } catch {
            FailureAlert.show(String(localized: "The files weren’t copied"), error, on: runner, over: window)
            return []
        }
    }

    private func take(
        _ paths: [String], on place: CopyPlace, into folder: String, over window: NSWindow?
    ) async -> [String] {
        let requests = paths.map { CopyRequest(source: $0, folder: folder, name: $0.lastPathComponent) }
        let groupID = UUID().uuidString
        let outcome = await copies.copy(requests, from: place, to: .runner(runner), groupID: groupID, over: window)
        if outcome.canBeUndone {
            undoManager.registerUndo(withTarget: self) { project in
                Task { await project.undoCopying(groupID, permanently: false, over: NSApp.keyWindow) }
            }
            undoManager.setActionName(String(localized: "Copy"))
        }
        return outcome.placed
    }

    private func undoCopying(_ groupID: String, permanently: Bool, over window: NSWindow?) async {
        do {
            let undo = AddingUndo(groupID: groupID, permanently: permanently)
            let outcomes: FileOutcomes = try await runner.client.request("files/undoAdding", undo)
            let left = outcomes.files.compactMap { file in
                file.error.map { CopyFailure(path: file.path.relative(to: project.path), error: $0) }
            }
            if !left.isEmpty {
                UndoFailures.show(left, over: window)
            }
        } catch let error as RunnerError where error.code == .noTrash {
            await askToDelete(groupID, over: window)
        } catch {
            FailureAlert.show(String(localized: "Copying couldn’t be undone"), error, on: runner, over: window)
        }
    }

    private func askToDelete(_ groupID: String, over window: NSWindow?) async {
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete what was copied permanently?")
        alert.informativeText = String(localized: "There’s no trash on \(runner.name), so you can’t get it back.")
        alert.addButton(withTitle: String(localized: "Delete")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        let response = if let window {
            await alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
        if response == .alertFirstButtonReturn {
            await undoCopying(groupID, permanently: true, over: window)
        }
    }
}

private enum UndoFailures {
    static func show(_ left: [CopyFailure], over window: NSWindow?) {
        let title = left.count == 1
            ? String(localized: "“\(left[0].path)” was left as it is")
            : String(localized: "\(left.count) items were left as they are")
        let text = Set(left.map { reason(for: $0.error) }).sorted().joined(separator: "\n")
        FailureAlert.show(title, text, over: window)
    }

    private static func reason(for error: any Error) -> String {
        switch (error as? RunnerError)?.code {
        case .outOfDate: String(localized: "It has changed since it was copied.")
        case .hasUnsavedEdits: String(localized: "It has unsaved edits.")
        case .notFound: String(localized: "What it replaced is no longer in the trash.")
        default: FailureText.text(for: error)
        }
    }
}

private nonisolated final class Counter: Sendable {
    private let count = Atomic(0)

    func next() -> Int {
        count.add(1, ordering: .relaxed).newValue
    }
}

/// Files another app makes only once they're dropped, such as an attachment or a photo.
private enum PromisedFiles {
    static func receive(_ promises: [NSFilePromiseReceiver], in folder: URL) async throws -> [String] {
        let queue = OperationQueue()
        var paths: [String] = []
        for promise in promises {
            let (files, file) = AsyncThrowingStream.makeStream(of: String.self)
            // It's called once for each file, on the queue.
            let expected = max(promise.fileTypes.count, 1)
            let arrived = Counter()
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { url, error in
                if let error {
                    file.finish(throwing: error)
                    return
                }
                file.yield(url.path(percentEncoded: false))
                if arrived.next() == expected {
                    file.finish()
                }
            }
            for try await path in files {
                paths.append(path.hasSuffix("/") ? String(path.dropLast()) : path)
            }
        }
        return paths
    }
}
#endif
