#if os(macOS)
import AppKit
import SwiftUI
import TransomKit

/// The window with every runner's recent projects.
final class ProjectsWindow {
    private let runners: Runners
    private var window: NSWindow?
    private var placement = ProjectPlacement.asPreferred

    init(runners: Runners) {
        self.runners = runners
    }

    func show(opening placement: ProjectPlacement = .asPreferred) {
        self.placement = placement
        let window = window ?? makeWindow()
        self.window = window
        window.subtitle = switch placement {
        case .asPreferred: ""
        case .tab: String(localized: "Open in a new tab")
        case .window: String(localized: "Open in a new window")
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// Asks for a folder on a runner, and opens it as a project.
    func chooseFolder(on runner: Runner) {
        guard runner.isThisMac else {
            show()
            let picker = RemoteFolderPicker(runner: runner) { [weak self] chosen in
                self?.window?.endSheet(self?.window?.attachedSheet ?? NSWindow())
                if let chosen {
                    self?.open(chosen.path, on: runner)
                }
            }
            window?.beginSheet(NSWindow(contentViewController: NSHostingController(rootView: picker)))
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = String(localized: "Choose a project’s folder.")
        panel.begin { [weak self] response in
            if response == .OK, let folder = panel.url {
                self?.open(folder.path(percentEncoded: false), on: runner)
            }
        }
    }

    private func open(_ path: String, on runner: Runner) {
        let placement = window?.isVisible == true ? placement : .asPreferred
        Task {
            do {
                ProjectWindows.shared.show(try await runner.addProject(at: path), on: runner, as: placement)
                window?.close()
            } catch {
                let title = String(localized: "“\(path.lastPathComponent)” couldn’t be opened")
                FailureAlert.show(title, error, on: runner, over: window?.isVisible == true ? window : nil)
            }
        }
    }

    private func makeWindow() -> NSWindow {
        let view = ProjectsView(runners: runners) { [weak self] entry, placement in
            ProjectWindows.shared.show(
                entry.project, on: entry.runner, as: placement ?? self?.placement ?? .asPreferred
            )
            self?.window?.close()
        } chooseFolder: { [weak self] runner in
            self?.chooseFolder(on: runner)
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Projects")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.setContentSize(NSSize(width: 560, height: 460))
        window.center()
        return window
    }
}

private struct ProjectsView: View {
    let runners: Runners
    /// Without a placement, it's the one the window was shown for.
    let open: (RunnerProject, ProjectPlacement?) -> Void
    let chooseFolder: (Runner) -> Void

    @State private var search = ""
    @State private var selected: String?
    @FocusState private var isListFocused: Bool

    private var projects: [RunnerProject] {
        RunnerProject.recent(on: runners.all).filter { entry in
            search.isEmpty || entry.project.name.localizedStandardContains(search)
                || entry.project.path.localizedStandardContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List(projects, selection: $selected) { entry in
                ProjectRow(entry: entry)
            }
            .focused($isListFocused)
            .contextMenu(forSelectionType: String.self) { ids in
                Button("Open") { openAll(ids) }
                Button("Open in New Tab") { openAll(ids, as: .tab) }
                Button("Open in New Window") { openAll(ids, as: .window) }
                Divider()
                Button("Remove from List") { forget(ids) }
            } primaryAction: { ids in
                openAll(ids)
            }
            .overlay {
                if projects.isEmpty {
                    empty
                }
            }
            Divider()
            footer
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search projects")
        .onSubmit(of: .search) {
            if let first = projects.first {
                open(first, nil)
            }
        }
        .onAppear { isListFocused = true }
        .frame(minWidth: 420, minHeight: 300)
    }

    @ViewBuilder
    private var empty: some View {
        if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if runners.all.contains(where: \.isConnected) {
            ContentUnavailableView(
                "No Projects Yet", systemImage: "folder", description: Text("Open a folder to start.")
            )
        } else {
            ContentUnavailableView {
                Label("No Runner to Open Projects With", systemImage: "bolt.horizontal.circle")
            } description: {
                Text("Turn on this Mac’s runner, or add another computer’s.")
            } actions: {
                Button("Runners…") {
                    NSApp.sendAction(#selector(AppDelegate.showRunners(_:)), to: nil, from: nil)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Runners…") {
                NSApp.sendAction(#selector(AppDelegate.showRunners(_:)), to: nil, from: nil)
            }
            Spacer()
            if runners.others.isEmpty {
                Button("Open Folder…") { chooseFolder(runners.thisMac) }
                    .disabled(!runners.thisMac.isConnected)
            } else {
                Menu("Open Folder On") {
                    ForEach(runners.all) { runner in
                        Button(runner.name) { chooseFolder(runner) }
                            .disabled(!runner.isConnected)
                    }
                }
                .fixedSize()
            }
        }
        .padding(12)
    }

    private func openAll(_ ids: Set<String>, as placement: ProjectPlacement? = nil) {
        for entry in projects where ids.contains(entry.id) {
            open(entry, placement)
        }
    }

    private func forget(_ ids: Set<String>) {
        for entry in projects where ids.contains(entry.id) {
            Task {
                do {
                    try await entry.runner.forgetProject(entry.project)
                } catch {
                    FailureAlert.show(
                        String(localized: "“\(entry.project.name)” couldn’t be removed"), error, on: entry.runner
                    )
                }
            }
        }
    }
}

private struct ProjectRow: View {
    private nonisolated static let iconWidth: CGFloat = 20
    private nonisolated static let spacing: CGFloat = 10

    let entry: RunnerProject

    var body: some View {
        HStack(spacing: Self.spacing) {
            Image(systemName: "folder")
                .foregroundStyle(.secondary)
                .frame(width: Self.iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.project.name)
                Text(verbatim: entry.project.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if !entry.runner.isThisMac {
                Label(entry.runner.name, systemImage: "desktopcomputer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(entry.runner.isConnected && entry.project.state != "missing" ? 1 : 0.5)
        .padding(.vertical, 3)
        // Without this, the line under a row starts at its last label, which is another computer's name.
        .alignmentGuide(.listRowSeparatorLeading) { _ in Self.iconWidth + Self.spacing }
    }
}
#endif
