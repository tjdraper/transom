#if os(macOS)
import SwiftUI
import TransomKit

/// Chooses a project's folder on another computer. Its path is typed, and the folders in the part typed so
/// far are listed below, filtered by the rest of it. Clicking one goes into it. The arrows highlight one
/// while the path keeps the keyboard, and Return goes into that one, or opens the path when none is.
struct RemoteFolderPicker: View {
    let runner: Runner
    /// Called with nil when nothing was chosen.
    let choose: (String?) -> Void

    private struct Row {
        let name: String
        let symbol: String
        /// What the path becomes when it's used.
        let path: String
        var isDimmed = false
    }

    @State private var path = ""
    @State private var selection: TextSelection?
    /// What each folder had when it was last listed, by its whole path, so going back shows it at once.
    @State private var listed: [String: [FolderEntry]] = [:]
    @State private var listingFailure: String?
    @State private var openingFailure: String?
    @State private var isOpening = false
    /// The row the arrows moved to, by its place among them.
    @State private var moved: Int?
    @FocusState private var isPathFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open a Folder on \(runner.name)")
                .font(.headline)
            VStack(spacing: 0) {
                pathField
                Divider()
                folders
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            HStack {
                Text(verbatim: openingFailure ?? "")
                    .font(.callout)
                    .foregroundStyle(.red)
                Spacer()
                Button("Cancel", role: .cancel) { choose(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Open", action: open)
                    .disabled(isOpening || !chosen.hasPrefix("/"))
            }
        }
        .padding(20)
        .frame(width: 560, height: 480)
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
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(rows.enumerated()), id: \.element.path) { index, row in
                        Button { go(to: row.path) } label: { label(for: row, isHighlighted: index == highlighted) }
                            .buttonStyle(.plain)
                    }
                    if listed[wholeFolder] != nil, suggestions.isEmpty {
                        Text(typed.name.isEmpty ? "No folders inside" : "No matching folders")
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                }
                .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: highlighted) { _, index in
                if let index, rows.indices.contains(index) {
                    proxy.scrollTo(rows[index].path)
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

    private func label(for row: Row, isHighlighted: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: row.symbol)
                .foregroundStyle(Color.accentColor)
                .frame(width: 20)
            Text(verbatim: row.name)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .opacity(row.isDimmed ? 0.5 : 1)
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .background(isHighlighted ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
        .contentShape(.rect)
    }

    // MARK: What's listed

    private var typed: TypedPath { TypedPath(path) }
    private var home: String? { runner.setup?.home }
    private var wholeFolder: String { TypedPath.expanded(typed.folder, home: home) }
    private var chosen: String { TypedPath.chosen(path, home: home) }

    private var suggestions: [String] {
        typed.suggestions(from: (listed[wholeFolder] ?? []).map(\.name))
    }

    private var rows: [Row] {
        let ignored = Set((listed[wholeFolder] ?? []).filter(\.ignored).map(\.name))
        let parent = typed.parentFolder(home: home).map { Row(name: "..", symbol: "arrow.turn.left.up", path: $0) }
        return [parent].compactMap(\.self) + suggestions.map { name in
            Row(
                name: name, symbol: "folder", path: typed.folder + name + "/",
                isDimmed: name.hasPrefix(".") || ignored.contains(name)
            )
        }
    }

    /// The row Return goes into: the one the arrows moved to, or the first match of a name that isn't whole.
    private var highlighted: Int? {
        if moved != nil || typed.name.isEmpty || suggestions.isEmpty || suggestions.contains(typed.name) {
            return moved
        }
        return 0
    }

    private func start() async {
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
                listingFailure = FailureText.text(for: error)
            }
        }
    }

    private func entries(of folder: String) async throws -> [FolderEntry] {
        let request = FolderListRequest(folders: [.init(path: folder)], follow: false)
        let list: FolderList = try await runner.client.request("folders/list", request)
        if let error = list.folders.first?.error {
            throw error
        }
        return (list.folders.first?.entries ?? []).filter { $0.kind == "folder" && $0.unusable != true }
    }

    // MARK: What's done

    private func go(to newPath: String) {
        path = newPath
        selection = TextSelection(insertionPoint: newPath.endIndex)
    }

    private func enterOrOpen() -> KeyPress.Result {
        if let highlighted, rows.indices.contains(highlighted) {
            go(to: rows[highlighted].path)
        } else {
            open()
        }
        return .handled
    }

    private func move(by step: Int) -> KeyPress.Result {
        guard !rows.isEmpty else {
            return .ignored
        }
        moved = highlighted.map { min(max($0 + step, 0), rows.count - 1) } ?? (step > 0 ? 0 : rows.count - 1)
        return .handled
    }

    private func complete() -> KeyPress.Result {
        guard !typed.name.isEmpty, let first = suggestions.first else {
            return .ignored
        }
        go(to: moved.map { rows[$0].path } ?? typed.folder + first + "/")
        return .handled
    }

    /// Only once the runner says it's a folder it can read.
    private func open() {
        let folder = chosen
        guard folder.hasPrefix("/"), !isOpening else {
            return
        }
        isOpening = true
        Task {
            defer { isOpening = false }
            do {
                _ = try await entries(of: folder)
                choose(folder)
            } catch {
                openingFailure = FailureText.text(for: error)
            }
        }
    }
}
#endif
