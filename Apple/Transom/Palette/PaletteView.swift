#if os(macOS)
import SwiftUI

struct PaletteView: View {
    let entries: [PaletteEntry]
    let recent: [String]
    /// Called with nil when it's closed without running anything.
    let run: (Command?) -> Void

    @State private var typed = ""
    @State private var chosen = 0
    @FocusState private var isFocused: Bool

    private var matches: [PaletteMatch] {
        PaletteSearch.matches(for: typed, in: entries, recent: recent)
    }

    var body: some View {
        let matches = matches
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Command", text: $typed, prompt: Text("Type a command"))
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .autocorrectionDisabled()
                    .focused($isFocused)
                    .onKeyPress(.return) { runChosen(matches) }
                    .onKeyPress(.downArrow) { move(by: 1, in: matches) }
                    .onKeyPress(.upArrow) { move(by: -1, in: matches) }
                    .onKeyPress(.escape) {
                        run(nil)
                        return .handled
                    }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            Divider()
            list(matches)
        }
        .ignoresSafeArea()
        .onAppear { isFocused = true }
        .onChange(of: typed) { chosen = 0 }
    }

    private func list(_ matches: [PaletteMatch]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(matches.enumerated()), id: \.element.id) { index, match in
                        Button { runIfPossible(match) } label: {
                            PaletteRow(match: match, isChosen: index == chosen)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == chosen ? .isSelected : [])
                    }
                }
                .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: chosen) {
                if matches.indices.contains(chosen) {
                    proxy.scrollTo(matches[chosen].id)
                }
            }
            .onChange(of: typed) {
                if let first = self.matches.first {
                    proxy.scrollTo(first.id)
                }
            }
        }
        .overlay {
            if matches.isEmpty {
                Text("No matching commands")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func move(by step: Int, in matches: [PaletteMatch]) -> KeyPress.Result {
        guard !matches.isEmpty else {
            return .handled
        }
        chosen = min(max(chosen + step, 0), matches.count - 1)
        // The keyboard stays in the field, so nothing else would say what it moved to.
        AccessibilityNotification.Announcement(matches[chosen].entry.name).post()
        return .handled
    }

    private func runChosen(_ matches: [PaletteMatch]) -> KeyPress.Result {
        if matches.indices.contains(chosen) {
            runIfPossible(matches[chosen])
        }
        return .handled
    }

    private func runIfPossible(_ match: PaletteMatch) {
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

    private var name: AttributedString {
        match.parts.reduce(into: AttributedString()) { name, part in
            var text = AttributedString(part.text)
            text.inlinePresentationIntent = part.isTyped ? .stronglyEmphasized : nil
            name += text
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.caption.bold())
                .opacity(match.entry.isOn ? 1 : 0)
                .frame(width: 16)
                .accessibilityHidden(!match.entry.isOn)
            Text(name)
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
        .foregroundStyle(isChosen ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
        .opacity(match.entry.isEnabled ? 1 : 0.4)
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .background(
            isChosen ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: .rect(cornerRadius: 6)
        )
        .contentShape(.rect)
    }
}
#endif
