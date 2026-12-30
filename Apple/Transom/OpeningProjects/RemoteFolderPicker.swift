#if os(macOS)
import SwiftUI
import TransomKit

/// Chooses a project's folder on another computer, or where a file goes there. The folder's path is typed, and
/// the folders in the part typed so far are listed below, filtered by the rest of it. Clicking one goes into
/// it. The arrows highlight one while the path keeps the keyboard, and Return goes into that one, or uses the
/// path when none is. When saving, files are listed too, and clicking one takes its name.
struct RemoteFolderPicker: View {
    /// What a folder is chosen for.
    enum Purpose {
        case openingProject
        /// With the name the file has now, and the folder it's in.
        case saving(name: String, folder: String)
    }

    let runner: Runner
    var purpose = Purpose.openingProject
    /// Called with nil when nothing was chosen, and with the whole path of the folder or the file.
    let choose: (String?) -> Void

    @State private var path = ""
    @State private var fileName = ""
    @State private var selection: TextSelection?
    /// What each folder had when it was last listed, by its whole path, so going back shows it at once.
    @State private var listed: [String: [FolderEntry]] = [:]
    @State private var listingFailure: String?
    @State private var openingFailure: String?
    @State private var isOpening = false
    @State private var isNamingFolder = false
    @State private var newFolderName = ""
    /// The row the arrows moved to, by its place among them.
    @State private var moved: Int?
    @FocusState private var isPathFocused: Bool
    @FocusState private var isNameFocused: Bool

    private var isSaving: Bool {
        if case .saving = purpose {
            return true
        }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isSaving ? "Save As on \(runner.name)" : "Open a Folder on \(runner.name)")
                .font(.headline)
            if isSaving {
                TextField("Name", text: $fileName, prompt: Text("Name"))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .focused($isNameFocused)
                    .onSubmit(open)
            }
            VStack(spacing: 0) {
                pathField
                Divider()
                folders
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            HStack {
                if isSaving {
                    Button("New Folder…", action: nameFolder)
                        .disabled(listed[wholeFolder] == nil)
                }
                Text(verbatim: openingFailure ?? "")
                    .font(.callout)
                    .foregroundStyle(.red)
                Spacer()
                Button("Cancel", role: .cancel) { choose(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(isSaving ? "Save" : "Open", action: open)
                    .disabled(isOpening || !chosen.hasPrefix("/") || (isSaving && !FileName.isUsable(fileName)))
            }
        }
        .padding(20)
        .frame(width: 560, height: 480)
        .alert("New Folder in “\(wholeFolder.lastPathComponent)”", isPresented: $isNamingFolder) {
            TextField("Name", text: $newFolderName)
            Button("Create", action: createFolder)
            Button("Cancel", role: .cancel) { isNamingFolder = false }
        }
        .task { await start() }
        .task(id: wholeFolder) { await list() }
        .onChange(of: path) {
            openingFailure = nil
            moved = nil
        }
    }

    private var pathField: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
                .foregroundStyle(.secondary)
            TextField("Path", text: $path, selection: $selection, prompt: Text(verbatim: "~/projects/website"))
                .textFieldStyle(.plain)
                .font(.body.monospaced())
                .autocorrectionDisabled()
                .focused($isPathFocused)
                // Submitting would select the whole path, and the next letter would replace it.
                .onKeyPress(.return) { enterOrOpen() }
                .onKeyPress(.downArrow) { move(by: 1) }
                .onKeyPress(.upArrow) { move(by: -1) }
                .onKeyPress(.tab) { complete() }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
    }

    private var folders: some View {
        let rows = rows
        let highlighted = rows.highlighted(moved: moved)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(rows.all.enumerated()), id: \.element.path) { index, row in
                        Button { use(row) } label: {
                            RemoteFolderRowView(row: row, isHighlighted: index == highlighted)
                        }
                        .buttonStyle(.plain)
                    }
                    if listed[wholeFolder] != nil, !rows.isMatched {
                        Text(rows.nothingMatched)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                }
                .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: highlighted) { _, index in
                if let index, rows.all.indices.contains(index) {
                    proxy.scrollTo(rows.all[index].path)
                }
            }
        }
        .overlay {
            if let listingFailure {
                Text(verbatim: listingFailure)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
            } else if listed[wholeFolder] == nil, !typed.folder.isEmpty {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    // MARK: What's listed

    private var typed: TypedPath { TypedPath(path) }
    private var home: String? { runner.setup?.home }
    private var wholeFolder: String { TypedPath.expanded(typed.folder, home: home) }
    private var chosen: String { TypedPath.chosen(path, home: home) }

    private var rows: RemoteFolderRows {
        RemoteFolderRows(listed[wholeFolder] ?? [], typed: typed, home: home, withFiles: isSaving)
    }

    private func start() async {
        if case let .saving(name, folder) = purpose {
            fileName = name
            go(to: folder.hasSuffix("/") ? folder : folder + "/")
            isNameFocused = true
            return
        }
        if path.isEmpty {
            go(to: home.map { $0 + "/" } ?? "/")
        }
        isPathFocused = true
        // Focusing the field selects all of it, and typing would then replace it.
        try? await Task.sleep(for: .milliseconds(50))
        selection = TextSelection(insertionPoint: path.endIndex)
    }

    private func list() async {
        let folder = wholeFolder
        guard folder.hasPrefix("/") else {
            return
        }
        listingFailure = nil
        do {
            listed[folder] = try await entries(of: TypedPath.chosen(folder, home: home))
        } catch {
            // Another folder is being typed, and that one is listed instead.
            if !Task.isCancelled {
                listed[folder] = nil
                listingFailure = FailureText.text(for: error, on: runner)
            }
        }
    }

    private func entries(of folder: String) async throws -> [FolderEntry] {
        let request = FolderListRequest(folders: [.init(path: folder)], follow: false)
        let list: FolderList = try await runner.client.request("folders/list", request)
        if let error = list.folders.first?.error {
            throw error
        }
        return list.folders.first?.entries ?? []
    }

    // MARK: What's done

    private func go(to newPath: String) {
        path = newPath
        selection = TextSelection(insertionPoint: newPath.endIndex)
    }

    /// Goes into a folder, or takes a file's name to save over it.
    private func use(_ row: RemoteFolderRows.Row) {
        guard row.isFile else {
            go(to: row.path)
            return
        }
        fileName = row.name
        moved = nil
        go(to: typed.folder)
        isNameFocused = true
    }

    private func nameFolder() {
        newFolderName = typed.name
        isNamingFolder = true
    }

    private func createFolder() {
        let name = newFolderName.trimmingCharacters(in: .whitespaces)
        let folder = typed.folder
        guard FileName.isUsable(name) else {
            openingFailure = String(localized: "“\(name)” can’t be a folder’s name.")
            return
        }
        let path = TypedPath.chosen(folder, home: home).appendingPathComponent(name)
        Task {
            do {
                let creation = FileCreation(path: path, isFolder: true)
                let _: Nothing = try await runner.client.request("files/create", creation)
                go(to: folder + name + "/")
            } catch {
                openingFailure = FailureText.text(for: error, on: runner)
            }
        }
    }

    private func enterOrOpen() -> KeyPress.Result {
        let rows = rows
        if let highlighted = rows.highlighted(moved: moved), rows.all.indices.contains(highlighted) {
            use(rows.all[highlighted])
        } else {
            open()
        }
        return .handled
    }

    private func move(by step: Int) -> KeyPress.Result {
        let rows = rows
        let last = rows.all.count - 1
        guard last >= 0 else {
            return .ignored
        }
        moved = rows.highlighted(moved: moved).map { min(max($0 + step, 0), last) } ?? (step > 0 ? 0 : last)
        return .handled
    }

    private func complete() -> KeyPress.Result {
        let rows = rows.all
        guard !typed.name.isEmpty, let first = rows.first else {
            return .ignored
        }
        use(moved.map { rows[$0] } ?? first)
        return .handled
    }

    /// Only once the runner says it's a folder it can read.
    private func open() {
        let folder = chosen
        guard folder.hasPrefix("/"), !isOpening, !isSaving || FileName.isUsable(fileName) else {
            return
        }
        isOpening = true
        Task {
            defer { isOpening = false }
            do {
                _ = try await entries(of: folder)
                choose(isSaving ? folder.appendingPathComponent(fileName) : folder)
            } catch {
                openingFailure = FailureText.text(for: error, on: runner)
            }
        }
    }
}
#endif
