#if os(macOS)
import AppKit
import SwiftUI
import TransomKit

/// Opens files and folders that come from outside the app's own windows: Finder, the Dock, ⌘O, and the `transom`
/// command. A folder is a project. A file goes in its project's window when that's open, and otherwise in one
/// without a project.
final class OutsideOpening {
    /// What the command starts the app with, since what it wants opened arrives only once there's a runner.
    private static let startedByCommand = "--started-by-command"

    private let runners: Runners
    // Windows that come back after a relaunch have to be there before it's known where a file goes.
    private var waiting: [() -> Void]? = []
    private var openingCount = 0

    init(runners: Runners) {
        self.runners = runners
    }

    /// Hears what the command asks for, from before there's a connection, so nothing is missed.
    func listen() {
        runners.thisMac.onOpenRequest = { [weak self] request in
            self?.whenStarted { $0.take(request) }
        }
    }

    /// Whether something is on its way to a window.
    var isOpening: Bool {
        openingCount > 0 || waiting?.isEmpty == false
    }

    /// Whether the app was opened to show something.
    var isExpected: Bool {
        isOpening || CommandLine.arguments.contains(Self.startedByCommand)
    }

    func start() {
        let held = waiting ?? []
        waiting = nil
        held.forEach { $0() }
    }

    private func whenStarted(_ act: @escaping (OutsideOpening) -> Void) {
        if waiting == nil {
            act(self)
        } else {
            waiting?.append { [weak self] in
                self.map(act)
            }
        }
    }

    // MARK: What asks

    func open(_ urls: [URL]) {
        let paths = urls.filter(\.isFileURL).map(\.pathWithoutSlash)
        whenStarted { opening in
            opening.whileOpening {
                await opening.open(paths, on: opening.runners.thisMac)
            }
        }
    }

    /// Asks for files and folders on a runner.
    func choose(on runner: Runner, over window: NSWindow?) {
        guard runner.isThisMac || window == nil else {
            chooseRemotely(on: runner, over: window)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.message = String(localized: "Choose files, or a project’s folder.")
        panel.begin { [weak self] response in
            if response == .OK {
                self?.open(panel.urls)
            }
        }
    }

    private func chooseRemotely(on runner: Runner, over window: NSWindow?) {
        let picker = RemoteFolderPicker(runner: runner, purpose: .opening) { [weak self, weak window] chosen in
            window?.attachedSheet.map { window?.endSheet($0) }
            guard let self, let chosen else {
                return
            }
            whileOpening {
                await self.open([OutsideItem(paths: [chosen.path], isFolder: chosen.isFolder)], on: runner)
            }
        }
        window?.beginSheet(NSWindow(contentViewController: NSHostingController(rootView: picker)))
    }

    /// The first app to take it is the one that shows it.
    private func take(_ request: OpenRequested) {
        let runner = runners.thisMac
        whileOpening { [self] in
            let reference = OpenRequestReference(id: request.id)
            let taken: Nothing? = try? await runner.client.request("open/take", reference)
            guard taken != nil else {
                return
            }
            NSApp.activate()
            let item = await OutsideItem.find(request.path)
            let place = request.line.map { line in
                EditorPosition.Place(line: line - 1, column: (request.column ?? 1) - 1)
            }
            let tabs = await open([item], on: runner, goingTo: place)
            guard request.untilClosed == true else {
                return
            }
            if let file = tabs.first?.file {
                file.commands.append(request.id)
            } else {
                // A command can't wait for a folder.
                let _: Nothing? = try? await runner.client.request("open/close", reference)
            }
        }
    }

    // MARK: Opening

    private func whileOpening(_ open: @escaping () async -> Void) {
        openingCount += 1
        Task {
            await open()
            openingCount -= 1
        }
    }

    private func open(_ paths: [String], on runner: Runner) async {
        var items: [OutsideItem] = []
        for path in paths {
            items.append(await OutsideItem.find(path))
        }
        await open(items, on: runner)
    }

    /// Opens what was dropped on an editor and belongs in another window.
    func open(_ items: [OutsideItem], on runner: Runner) {
        whileOpening {
            await self.open(items, on: runner)
        }
    }

    /// Folders are first, so a file in one that was opened with it goes there. Gives the files' tabs.
    @discardableResult
    private func open(
        _ items: [OutsideItem], on runner: Runner, goingTo place: EditorPosition.Place? = nil
    ) async -> [FileTab] {
        for item in items where item.isFolder {
            await openProject(at: item.paths[0], on: runner)
        }
        return items.filter { !$0.isFolder }.compactMap { item in
            switch FileDestination.of(item, on: runner) {
            case let .project(project, path):
                ProjectWindows.shared.open(path, in: project, goingTo: place)
            case let .loose(path):
                ProjectWindows.shared.openLoose(path, on: runner, goingTo: place)
            }
        }
    }

    private func openProject(at path: String, on runner: Runner) async {
        await runner.triedToConnect()
        do {
            ProjectWindows.shared.show(try await runner.addProject(at: path), on: runner)
        } catch {
            let title = String(localized: "“\(path.lastPathComponent)” couldn’t be opened")
            FailureAlert.show(title, error, on: runner)
        }
    }
}

/// The window a file belongs in.
enum FileDestination {
    case project(OpenProject, path: String)
    case loose(path: String)

    static func of(_ item: OutsideItem, on runner: Runner) -> FileDestination {
        let projects = ProjectWindows.shared.projects.filter { $0.runner === runner }
        if let place = item.place(among: projects.map(\.project.path)),
           let project = projects.first(where: { $0.project.path == place.folder }) {
            return .project(project, path: place.path)
        }
        // By the path it has in its project, a command can open that later.
        return .loose(path: item.place(among: runner.projects.map(\.path))?.path ?? item.paths[0])
    }
}

extension URL {
    /// A folder's ends in a slash.
    var pathWithoutSlash: String {
        let path = path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
#endif
