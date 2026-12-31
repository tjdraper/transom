#if os(macOS)
import SwiftUI
import TransomCore

/// Which theme goes with each of the system's appearances, and the files that can't be used as one.
struct ThemeSettingsView: View {
    var body: some View {
        Form {
            section(for: .light, titled: "When the Mac Is Light")
            section(for: .dark, titled: "When the Mac Is Dark")
            problems
        }
        .formStyle(.grouped)
    }

    private func section(for appearance: ThemeFile.Appearance, titled title: LocalizedStringKey) -> some View {
        let chosen = Themes.shared.chosen(for: appearance)
        let asked = Settings.shared.display.themes[appearance]
        return Section {
            HStack {
                Picker("Theme", selection: choice(for: appearance)) {
                    ForEach(Themes.shared.all(for: appearance), id: \.id) { theme in
                        Text(verbatim: theme.name).tag(theme.id)
                    }
                    if chosen.id != asked {
                        Text("\(asked) (not here)").tag(asked)
                    }
                }
                OnlyHereButton(names: [ThemeChoice.name(for: appearance)])
            }
            ThemeSample(theme: Themes.shared.current(isDark: appearance == .dark))
                .accessibilityHidden(true)
        } header: {
            Text(title)
        } footer: {
            if appearance == .dark {
                Text("Themes in the settings folder’s “Themes” folder are listed too.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func choice(for appearance: ThemeFile.Appearance) -> Binding<String> {
        Binding { Settings.shared.display.themes[appearance] } set: { id in
            SettingsAlert.showIfNeeded(for: .settings) {
                try Settings.shared.changeDisplay { $0.themes[appearance] = id }
            }
        }
    }

    @ViewBuilder private var problems: some View {
        let themes = Themes.shared
        if !themes.unusable.isEmpty || !themes.partlyWrong.isEmpty {
            Section("Files with Problems") {
                ForEach(themes.unusable, id: \.self) { file in
                    ProblemRow(file: file, problem: String(localized: "Can’t be used as a theme"))
                }
                ForEach(themes.partlyWrong, id: \.id) { theme in
                    ProblemRow(
                        file: "\(theme.id).json",
                        problem: String(localized: "Not colors: \(theme.wrong.formatted())")
                    )
                }
            }
        }
    }
}

/// A file in the settings folder that can't be used, and why.
struct ProblemRow: View {
    let file: String
    let problem: String

    var body: some View {
        LabeledContent {
            Text(verbatim: problem)
        } label: {
            Label {
                Text(verbatim: file)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }
}

/// A little code in a theme, and in the editor's font.
private struct ThemeSample: View {
    private static let lines: [[(String, transom.StyleId)]] = [
        [("// Adds up a cart", .Comment)],
        [("func", .Keyword), (" ", .Variable), ("total", .Function), ("(", .Punctuation), ("items", .Parameter),
         (": [", .Punctuation), ("Item", .Type), ("]) {", .Punctuation)],
        [("    print", .Function), ("(", .Punctuation), ("\"Total\"", .String), (", ", .Punctuation),
         ("42", .Number), (")", .Punctuation)],
    ]

    let theme: EditorTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Self.lines.indices, id: \.self) { index in
                Text(sample(Self.lines[index]))
            }
        }
        .font(Font(EditorFont.current(tabColumns: 4).font as CTFont))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(cgColor: theme.background), in: .rect(cornerRadius: 6))
    }

    private func sample(_ pieces: [(String, transom.StyleId)]) -> AttributedString {
        pieces.reduce(into: AttributedString()) { line, piece in
            var text = AttributedString(piece.0)
            text.foregroundColor = Color(cgColor: theme.style(piece.1).color)
            line += text
        }
    }
}
#endif
