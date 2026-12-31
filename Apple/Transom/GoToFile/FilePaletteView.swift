#if os(macOS)
import SwiftUI

struct FilePaletteView: View {
    @Bindable var finder: FileFinder
    let close: () -> Void

    var body: some View {
        PaletteList(
            label: String(localized: "File"), prompt: prompt, typed: $finder.typed, items: finder.files,
            emptyText: emptyText, spoken: { "\($0.name.string), \($0.folder.string)" },
            choose: finder.choose, close: close,
            row: { file, isChosen in FileRow(file: file, isChosen: isChosen) },
            accessory: { ignoredToggle }
        )
    }

    private var prompt: String {
        switch finder.kind {
        case .any: String(localized: "Go to a file, such as Cart.php:42")
        case .recent: String(localized: "Recent files")
        }
    }

    private var emptyText: String {
        if let failure = finder.failure {
            return failure
        }
        guard !finder.isFinding else {
            return ""
        }
        return finder.query.name.isEmpty
            ? String(localized: "No recent files") : String(localized: "No matching files")
    }

    @ViewBuilder private var ignoredToggle: some View {
        if finder.kind == .any, let command = Command.withID("searchOption.ignored") {
            Toggle(command.title, systemImage: "eye.slash", isOn: $finder.includesIgnored)
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .help(command.title)
        }
    }
}

private struct FileRow: View {
    let file: ListedFile
    let isChosen: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: FileSymbol.name(for: file.path))
                .foregroundStyle(isChosen ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(file.name.attributed)
                .lineLimit(1)
                .layoutPriority(1)
            Text(file.folder.attributed)
                .font(.callout)
                .foregroundStyle(isChosen ? AnyShapeStyle(.primary.opacity(0.8)) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 0)
        }
        .help(file.path)
    }
}
#endif
