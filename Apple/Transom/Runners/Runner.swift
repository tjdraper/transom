#if os(macOS)
import Foundation
import Observation
import os
import TransomKit

/// A runner the app stays connected to: this Mac's own, or one it's paired with.
@Observable
final class Runner: Identifiable {
    nonisolated static let thisMacID = "this-mac"

    private static let logger = Logger(subsystem: "transom.app", category: "connection")

    let id: String
    /// Nil for this Mac's.
    let paired: PairedRunner?
    /// What the person calls it.
    var name: String
    private(set) var state = ConnectionState.connecting
    /// The most recently opened first.
    private(set) var projects: [Project] = []
    private(set) var setup: RunnerStatus?
    /// The paths of its scratch files, open or not.
    private(set) var scratchFiles: [String] = []
    /// The last device that paired in a window opened here.
    private(set) var lastPairing: PairingCompleted?
    /// False when this Mac's disk can't take what's typed before the runner has it.
    private(set) var isKeepingEdits = true
    @ObservationIgnored let client: RunnerClient
    @ObservationIgnored let files = OpenFiles()
    /// Called with each new connection.
    @ObservationIgnored var onConnect: (() -> Void)?
    /// Called when the `transom` command wants a file shown.
    @ObservationIgnored var onOpenRequest: ((OpenRequested) -> Void)?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var followers: [WeakFollower] = []

    private struct WeakFollower {
        weak var workspace: Workspace?
    }

    var isThisMac: Bool {
        paired == nil
    }

    var isConnected: Bool {
        if case .connected = state {
            return true
        }
        return false
    }

    init(id: String, name: String, paired: PairedRunner?, client: RunnerClient) {
        self.id = id
        self.name = name
        self.paired = paired
        self.client = client
        listening = Task { [weak self, client] in
            await client.start()
            for await event in client.events {
                guard let self else {
                    return
                }
                await self.take(event)
            }
        }
    }

    /// Tells `workspace` whenever the connection, its folders, or its unsaved files change.
    func follow(with workspace: Workspace) {
        followers.removeAll { $0.workspace == nil }
        followers.append(WeakFollower(workspace: workspace))
    }

    /// Waits until it's known whether there's a connection, right after the app opened.
    func triedToConnect() async {
        for await isTrying in Observations({ [weak self] in self?.state == .connecting }) where !isTrying {
            return
        }
    }

    func retry() {
        Task { await client.retry() }
    }

    func stop() {
        listening?.cancel()
        Task { await client.stop() }
    }

    func addProject(at path: String) async throws -> Project {
        let added: AddedProject = try await client.request("projects/add", PathReference(path: path))
        return added.project
    }

    func forgetProject(_ project: Project) async throws {
        let _: Nothing = try await client.request("projects/remove", ProjectReference(id: project.id))
    }

    /// Has the trees list the folder that something was in, once it's found to be gone.
    func isGone(_ path: String) {
        for project in openProjects {
            project.recentFiles.remove(path)
            Task { await project.folders.gone(path) }
        }
    }

    func readSetup() async throws {
        setup = try await client.request("runner/status", Nothing())
    }

    private var workspaces: [Workspace] {
        followers.compactMap(\.workspace)
    }

    private var openProjects: [OpenProject] {
        workspaces.compactMap(\.openProject)
    }

    private func take(_ event: RunnerEvent) async {
        switch event {
        case let .state(state):
            await changed(to: state)
        case let .projects(projects):
            self.projects = projects
        case let .foldersChanged(paths):
            openProjects.forEach { $0.folders.changed(paths) }
        case let .editorConfigChanged(projectID):
            files(inProject: projectID).forEach { $0.readEditorConfig() }
        case let .lastCommitChanged(projectID):
            files(inProject: projectID).forEach { $0.readLastCommit() }
        case let .marked(folders):
            openProjects.forEach { $0.folders.marked(folders) }
        case let .unsaved(unsaved):
            show(unsaved)
        case let .paired(pairing):
            lastPairing = pairing
        case let .openRequested(request):
            onOpenRequest?(request)
        case let .keepingEdits(isKeeping):
            setKeepingEdits(isKeeping)
        }
    }

    /// Makes an empty scratch file, and gives its path.
    func makeScratch() async throws -> String {
        let path = try await client.makeScratch()
        if !scratchFiles.contains(path) {
            scratchFiles.append(path)
        }
        return path
    }

    /// `listed` is the unsaved files in no project, which scratch files come with.
    private func takeScratchFiles(from listed: [UnsavedDocument]) {
        scratchFiles = listed.filter(\.isScratch).map(\.path)
    }

    private func show(_ unsaved: UnsavedDocuments) {
        if unsaved.projectID == nil {
            takeScratchFiles(from: unsaved.documents)
        }
        for workspace in workspaces where workspace.projectID == unsaved.projectID {
            workspace.unsaved = unsaved.documents.filter { !$0.isScratch }
        }
    }

    private func setKeepingEdits(_ isKeeping: Bool) {
        isKeepingEdits = isKeeping
        if !isKeeping {
            Self.logger.error("edits waiting for a runner can't be kept on disk, or some couldn't be read")
        }
    }

    private func files(inProject projectID: String) -> [OpenFile] {
        let folders = openProjects.filter { $0.project.id == projectID }.map(\.project.path)
        return files.all.filter { file in folders.contains { file.path.isInside($0) } }
    }

    private func changed(to state: ConnectionState) async {
        self.state = state
        guard isConnected else {
            Self.logger.info("not connected to a runner")
            // The runner has told them that nobody can say when their files are closed.
            files.all.forEach { $0.forgetCommands() }
            return
        }
        Self.logger.info("connected to a runner")
        onConnect?()
        let open = openProjects
        for workspace in workspaces {
            workspace.connected()
        }
        files.all.forEach { $0.automaticSaving.resume() }
        // Those in a project ask once the runner has opened it, and hears of their changes only then.
        for file in files.all where !open.contains(where: { file.path.isInside($0.project.path) }) {
            file.askAgain()
        }
        do {
            let list: ProjectList = try await client.request("projects/list", Nothing())
            projects = list.projects
            try await readSetup()
            takeScratchFiles(from: try await client.looseUnsaved())
        } catch {
            // The connection was lost again, and the next one asks again.
            Self.logger.info("a runner went away while saying how it is")
        }
    }
}
#endif
