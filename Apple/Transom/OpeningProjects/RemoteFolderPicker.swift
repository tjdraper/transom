#if os(macOS)
import SwiftUI
import TransomKit

/// Browses another computer's folders to choose a project's.
struct RemoteFolderPicker: View {
    let runner: Runner
    /// Called with nil when nothing was chosen.
    let choose: (String?) -> Void

    @State private var folder = ""
    @State private var typed = ""
    @State private var folders: [FolderEntry] = []
    @State private var selected: String?
    @State private var failure: String?
    @State private var isListing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open a Folder on \(runner.name)")
                .font(.headline)
            HStack {
                Button("Enclosing Folder", systemImage: "chevron.up") { go(to: folder.parentPath) }
                    .labelStyle(.iconOnly)
                    .disabled(folder == "/" || folder.isEmpty)
                TextField("Folder", text: $typed)
                    .onSubmit { go(to: typed) }
            }
            List(folders, id: \.name, selection: $selected) { entry in
                Label {
                    Text(verbatim: entry.name)
                } icon: {
                    Image(systemName: "folder")
                }
                .opacity(entry.name.hasPrefix(".") || entry.ignored ? 0.5 : 1)
            }
            .contextMenu(forSelectionType: String.self) { _ in
                EmptyView()
            } primaryAction: { names in
                if let name = names.first {
                    go(to: folder.appendingPathComponent(name))
                }
            }
            .overlay {
                if let failure {
                    Text(verbatim: failure)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            HStack {
                Text(verbatim: chosen)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer()
                Button("Cancel", role: .cancel) { choose(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Open") { choose(chosen) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty || failure != nil || isListing)
            }
        }
        .padding(20)
        .frame(width: 520, height: 460)
        .task { go(to: runner.setup?.home ?? "/") }
    }

    private var chosen: String {
        selected.map(folder.appendingPathComponent) ?? folder
    }

    private func go(to path: String) {
        let path = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        isListing = true
        Task {
            defer { isListing = false }
            do {
                let request = FolderListRequest(folders: [.init(path: path)], follow: false)
                let list: FolderList = try await runner.client.request("folders/list", request)
                let listed = list.folders.first
                folders = (listed?.entries ?? []).filter { $0.kind == "folder" && $0.unusable != true }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                failure = listed?.error.map(FailureText.text)
            } catch {
                folders = []
                failure = FailureText.text(for: error)
            }
            folder = path
            typed = path
            selected = nil
        }
    }
}
#endif
