#if os(macOS)
import SwiftUI

struct PaletteView: View {
    let entries: [PaletteEntry]
    let recent: [String]
    /// Called with nil when it's closed without running anything.
    let run: (Command?) -> Void

    @State private var typed = ""

    var body: some View {
        PaletteList(
            label: String(localized: "Command"), prompt: String(localized: "Type a command"), typed: $typed,
            items: PaletteSearch.matches(for: typed, in: entries, recent: recent),
            emptyText: String(localized: "No matching commands"), spoken: { $0.entry.name },
            choose: runIfPossible, close: { run(nil) },
            row: { match, isChosen in PaletteRow(match: match, isChosen: isChosen) },
            accessory: { EmptyView() }
        )
    }

    private func runIfPossible(_ match: PaletteMatch?) {
        guard let match else {
            return
        }
        if match.entry.isEnabled {
            run(match.entry.command)
        } else {
            NSSound.beep()
        }
    }
}

private struct PaletteRow: View {
    let match: PaletteMatch
    let isChosen: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.caption.bold())
                .opacity(match.entry.isOn ? 1 : 0)
                .frame(width: 16)
                .accessibilityHidden(!match.entry.isOn)
            Text(match.name.attributed)
                .lineLimit(1)
            Text(verbatim: match.entry.command.menus.joined(separator: " ▸ "))
                .font(.callout)
                .foregroundStyle(isChosen ? AnyShapeStyle(.primary.opacity(0.8)) : AnyShapeStyle(.secondary))
                .lineLimit(1)
            Spacer(minLength: 12)
            if let shortcut = match.entry.command.shortcuts.first {
                Text(verbatim: shortcut.symbols)
                    .foregroundStyle(isChosen ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            }
        }
        .opacity(match.entry.isEnabled ? 1 : 0.4)
    }
}
#endif
