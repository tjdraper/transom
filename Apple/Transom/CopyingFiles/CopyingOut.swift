#if os(macOS)
import AppKit
import TransomKit
import UniformTypeIdentifiers

/// A file on another computer, which the app that it's dropped on gets once it's been fetched. The app's own
/// editors and trees find what they read from the start.
nonisolated final class TreeFilePromise: NSFilePromiseProvider {
    private let strings: [NSPasteboard.PasteboardType: String]
    private let item: Data

    private init(strings: [NSPasteboard.PasteboardType: String], item: Data) {
        self.strings = strings
        self.item = item
        super.init()
    }

    @MainActor
    static func make(for item: TreeItem, in project: OpenProject, over window: NSWindow?) -> TreeFilePromise {
        let promise = TreeFilePromise(
            strings: item.pasteboardStrings, item: item.pasteboardData(on: project.runner)
        )
        let fetcher = PromisedFileFetcher(path: item.path, project: project, window: window)
        promise.fileType = type(of: item).identifier
        promise.delegate = fetcher
        // Only this keeps it, for as long as something can still be dropped.
        promise.userInfo = fetcher
        return promise
    }

    @MainActor
    private static func type(of item: TreeItem) -> UTType {
        if item.isFolder, !item.isLink {
            return .folder
        }
        return UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data
    }

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        super.writableTypes(for: pasteboard) + [.transomTreeItem] + strings.keys
    }

    override func writingOptions(
        forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard
    ) -> NSPasteboard.WritingOptions {
        let isOwn = type == .transomTreeItem || strings[type] != nil
        return isOwn ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        type == .transomTreeItem ? item : strings[type] ?? super.pasteboardPropertyList(forType: type)
    }
}

private final class PromisedFileFetcher: NSObject, NSFilePromiseProviderDelegate {
    private let path: String
    private let project: OpenProject
    private weak var window: NSWindow?
    private let queue = OperationQueue()

    init(path: String, project: OpenProject, window: NSWindow?) {
        self.path = path
        self.project = project
        self.window = window
    }

    func filePromiseProvider(_: NSFilePromiseProvider, fileNameForType _: String) -> String {
        path.lastPathComponent
    }

    func operationQueue(for _: NSFilePromiseProvider) -> OperationQueue {
        queue
    }

    nonisolated func filePromiseProvider(
        _: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping @Sendable ((any Error)?) -> Void
    ) {
        Task { @MainActor in
            completionHandler(await fetch(to: url))
        }
    }

    private func fetch(to url: URL) async -> (any Error)? {
        let destination = url.deletingLastPathComponent().path(percentEncoded: false)
        let request = CopyRequest(source: path, folder: destination, name: url.lastPathComponent)
        let outcome = await project.copies.copy([request], from: .runner(project.runner), to: .thisMac, over: window)
        if outcome.wasCancelled {
            return CocoaError(.userCancelled)
        }
        return outcome.placed.isEmpty ? CocoaError(.fileWriteUnknown) : nil
    }
}

extension TreeItem {
    /// What the app's own editors and trees read.
    var pasteboardStrings: [NSPasteboard.PasteboardType: String] {
        isFolder ? [.transomTreePath: path] : [.transomTreePath: path, .transomTreeFile: path]
    }

    func pasteboardData(on runner: Runner) -> Data {
        // Two strings always encode.
        let fromTree = IncomingFiles.FromTree(runnerID: runner.id, path: path, isFolder: isFolder)
        return (try? JSONEncoder().encode(fromTree)) ?? Data()
    }

    /// The file itself, for a project on this Mac, or only what Transom reads.
    func pasteboardItem(on runner: Runner, withFile: Bool = true) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for (type, string) in pasteboardStrings {
            item.setString(string, forType: type)
        }
        item.setData(pasteboardData(on: runner), forType: .transomTreeItem)
        if withFile, runner.isThisMac {
            item.setString(URL(filePath: path).absoluteString, forType: .fileURL)
        }
        return item
    }
}

extension FileTreePane {
    /// Saves one thing under a name, or several in a folder.
    @objc func saveCopy(_: Any?) {
        let items = outermost(chosen)
        guard let window = view.window, let first = items.first else {
            return
        }
        if items.count == 1 {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = first.name
            panel.message = String(localized: "The copy has what’s on disk, without unsaved edits.")
            panel.beginSheetModal(for: window) { [self] response in
                if response == .OK, let url = panel.url {
                    let folder = url.deletingLastPathComponent().path(percentEncoded: false)
                    save([CopyRequest(source: first.path, folder: folder, name: url.lastPathComponent, replaces: true)])
                }
            }
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = String(localized: "Save Copies")
            panel.message = String(localized: "The copies have what’s on disk, without unsaved edits.")
            panel.beginSheetModal(for: window) { [self] response in
                if response == .OK, let url = panel.url {
                    let folder = url.path(percentEncoded: false)
                    save(items.map { CopyRequest(source: $0.path, folder: folder, name: $0.name) })
                }
            }
        }
    }

    private func save(_ requests: [CopyRequest]) {
        let window = view.window
        Task { [project] in
            await project.copies.copy(requests, from: .runner(project.runner), to: .thisMac, over: window)
        }
    }

    /// Leaves out what's inside something else that's there too, since it comes with that.
    func outermost(_ items: [TreeItem]) -> [TreeItem] {
        items.filter { item in !items.contains { item.path.isInside($0.path) } }
    }
}
#endif
