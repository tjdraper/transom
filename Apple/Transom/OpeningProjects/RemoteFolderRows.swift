#if os(macOS)
import SwiftUI
import TransomKit

/// What's listed below a path while it's typed: the folder above, the folders that match, and then the files, when
/// one is being saved. While a file's name is typed, the files that match it are first.
struct RemoteFolderRows {
    struct Row {
        let name: String
        let symbol: String
        /// What the path becomes when it's used. A file's is its own.
        let path: String
        var isFile = false
        var isDimmed = false
    }

    let all: [Row]
    /// Whether anything matches what's typed.
    let isMatched: Bool
    /// Whether what's typed is the whole name of a folder.
    private let isFolderNamed: Bool
    private let isNameTyped: Bool
    private let isFiltered: Bool
    private let hasFiles: Bool

    /// `fileName` is what's typed of a file's name, which leaves every folder there to go into.
    init(_ entries: [FolderEntry], typed: TypedPath, home: String?, withFiles: Bool, fileName: String = "") {
        func suggestions(of kind: String) -> [String] {
            typed.suggestions(from: entries.filter { $0.kind == kind && $0.unusable != true }.map(\.name))
        }
        let folders = suggestions(of: "folder")
        var files = withFiles ? suggestions(of: "file") : []
        if !fileName.isEmpty {
            let named = entries.filter { $0.kind == "file" && $0.unusable != true }.map(\.name)
            files = TypedPath.suggestions(for: fileName, from: named)
        }
        let ignored = Set(entries.filter(\.ignored).map(\.name))
        func isDimmed(_ name: String) -> Bool {
            name.hasPrefix(".") || ignored.contains(name)
        }
        let parent = typed.parentFolder(home: home).map { Row(name: "..", symbol: "arrow.turn.left.up", path: $0) }
        let folderRows = [parent].compactMap(\.self) + folders.map { name in
            Row(name: name, symbol: "folder", path: typed.folder + name + "/", isDimmed: isDimmed(name))
        }
        let fileRows = files.map { name in
            Row(name: name, symbol: "doc", path: typed.folder + name, isFile: true, isDimmed: isDimmed(name))
        }
        all = fileName.isEmpty ? folderRows + fileRows : fileRows + folderRows
        isMatched = !folders.isEmpty || !files.isEmpty
        isFolderNamed = folders.contains(typed.name)
        isNameTyped = !typed.name.isEmpty
        isFiltered = isNameTyped || !fileName.isEmpty
        hasFiles = withFiles
    }

    var nothingMatched: LocalizedStringKey {
        if hasFiles {
            return isFiltered ? "Nothing matches" : "Nothing inside"
        }
        return isFiltered ? "No matching folders" : "No folders inside"
    }

    /// The row Return uses: the one the arrows moved to, or the first match of a name that isn't whole.
    func highlighted(moved: Int?) -> Int? {
        moved ?? (isNameTyped && isMatched && !isFolderNamed ? 0 : nil)
    }
}

struct RemoteFolderRowView: View {
    let row: RemoteFolderRows.Row
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: row.symbol)
                .foregroundStyle(row.isFile ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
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
}

struct RemoteFolderListView: View {
    let rows: RemoteFolderRows
    let highlighted: Int?
    let isListed: Bool
    let failure: String?
    let use: (RemoteFolderRows.Row) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(rows.all.enumerated()), id: \.element.path) { index, row in
                        Button { use(row) } label: {
                            RemoteFolderRowView(row: row, isHighlighted: index == highlighted)
                        }
                        .buttonStyle(.plain)
                    }
                    if isListed, !rows.isMatched {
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
            .onChange(of: rows.all.first?.path) { _, first in
                if let first {
                    proxy.scrollTo(first, anchor: .top)
                }
            }
        }
        .overlay {
            if let failure {
                Text(verbatim: failure)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
            } else if !isListed {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }
}
#endif
