#if os(macOS)
import SwiftUI

/// A field, and what's found for what's typed in it. The keyboard stays in the field.
struct PaletteList<Item: Identifiable, Row: View, Accessory: View>: View {
    let label: String
    let prompt: String
    @Binding var typed: String
    let items: [Item]
    /// What it says without any.
    let emptyText: String
    /// What VoiceOver says as the arrows reach one.
    let spoken: (Item) -> String
    /// Called with nil for Return when there are none.
    let choose: (Item?) -> Void
    let close: () -> Void
    @ViewBuilder let row: (Item, Bool) -> Row
    @ViewBuilder let accessory: () -> Accessory

    @State private var chosen = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(label, text: $typed, prompt: Text(prompt))
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .autocorrectionDisabled()
                    .focused($isFocused)
                    .onKeyPress(.return) {
                        choose(items.indices.contains(chosen) ? items[chosen] : nil)
                        return .handled
                    }
                    .onKeyPress(.downArrow) { move(by: 1) }
                    .onKeyPress(.upArrow) { move(by: -1) }
                    .onKeyPress(.escape) {
                        close()
                        return .handled
                    }
                accessory()
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            Divider()
            list
        }
        .ignoresSafeArea()
        .onAppear { isFocused = true }
        .onChange(of: typed) { chosen = 0 }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        Button { choose(item) } label: {
                            row(item, index == chosen)
                                .foregroundStyle(
                                    index == chosen ? Color(nsColor: .alternateSelectedControlTextColor) : .primary
                                )
                                .padding(.horizontal, 8)
                                .frame(minHeight: 28)
                                .background(
                                    index == chosen ? Color(nsColor: .selectedContentBackgroundColor) : .clear,
                                    in: .rect(cornerRadius: 6)
                                )
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == chosen ? .isSelected : [])
                    }
                }
                .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: chosen) {
                if items.indices.contains(chosen) {
                    proxy.scrollTo(items[chosen].id)
                }
            }
            .onChange(of: items.first?.id) {
                if let first = items.first, chosen == 0 {
                    proxy.scrollTo(first.id)
                }
            }
        }
        .overlay {
            if items.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func move(by step: Int) -> KeyPress.Result {
        guard !items.isEmpty else {
            return .handled
        }
        chosen = min(max(chosen + step, 0), items.count - 1)
        // The keyboard stays in the field, so nothing else would say what it moved to.
        AccessibilityNotification.Announcement(spoken(items[chosen])).post()
        return .handled
    }
}
#endif
