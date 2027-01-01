#if os(macOS)
import SwiftUI

/// How Markdown files open and are typed in, how their previews look, and which images those load by themselves.
struct MarkdownSettingsView: View {
    @State private var newDomain = ""
    @State private var isWrong = false

    private var preview: PreviewSettings {
        Settings.shared.display.preview
    }

    var body: some View {
        Form {
            files
            Section {
                row(PreviewSettings.fontName) {
                    Picker("Font", selection: value(\.fontName)) {
                        Text("System Font").tag(String?.none)
                        Divider()
                        ForEach(fontNames, id: \.self) { name in
                            Text(verbatim: name).tag(Optional(name))
                        }
                    }
                }
                row(PreviewSettings.sizeName) {
                    LabeledContent("Text size") {
                        Stepper(value: value(\.size), in: PreviewSettings.sizes, step: 1) {
                            Text("\(Double(preview.size).formatted()) pt")
                                .monospacedDigit()
                        }
                    }
                }
                row(PreviewSettings.lineSpacingName) {
                    LabeledContent("Line spacing") {
                        Stepper {
                            Text(Double(preview.lineSpacing).formatted(.number.precision(.fractionLength(1 ... 2))))
                                .monospacedDigit()
                        } onIncrement: {
                            stepLineSpacing(isUp: true)
                        } onDecrement: {
                            stepLineSpacing(isUp: false)
                        }
                    }
                }
                row(PreviewSettings.widthName) {
                    Picker("Widest text", selection: value(\.width)) {
                        ForEach(PreviewSettings.Width.allCases, id: \.self) { width in
                            Text(width.title).tag(width)
                        }
                    }
                }
            } header: {
                Text("Markdown Previews")
            } footer: {
                Text("""
                Headings and code are sized to go with the text. Code has the editor’s font, and blocks of it \
                have its line spacing.
                """)
                    .foregroundStyle(.secondary)
            }
            domains
        }
        .formStyle(.grouped)
    }

    private var files: some View {
        Section {
            row(PreviewSettings.opensAsName) {
                Picker("Open files in", selection: value(\.opensAs)) {
                    Text("Code").tag(PreviewMode.code)
                    Text("Code and Preview").tag(PreviewMode.both)
                    Text("Preview").tag(PreviewMode.preview)
                    Text("Editing Preview").tag(PreviewMode.editing)
                }
            }
            row(PreviewSettings.curlsQuotesName) {
                Toggle("Type curly quotes and apostrophes", isOn: value(\.curlsQuotes))
            }
        } header: {
            Text("Markdown Files")
        } footer: {
            Text("""
            A file that’s open already stays as it is, and a search result always opens in the code. Quotes in \
            code, HTML tags, and links’ addresses stay straight. Undo brings back the straight quote.
            """)
            .foregroundStyle(.secondary)
        }
    }

    private var domains: some View {
        Section {
            ForEach(preview.imageDomains.names, id: \.self) { name in
                HStack {
                    Text(verbatim: name)
                    Spacer()
                    Button { change { $0.imageDomains.remove(name) } } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove from the list")
                    .accessibilityLabel("Remove \(name) from the list")
                }
            }
            HStack {
                TextField("Add a domain", text: $newDomain, prompt: Text(verbatim: "example.com"))
                    .onSubmit(add)
                    .onChange(of: newDomain) { isWrong = false }
                Button("Add", action: add)
                    .disabled(newDomain.isEmpty)
            }
            if isWrong {
                Text("That isn’t a domain.")
                    .foregroundStyle(.red)
            }
        } header: {
            HStack {
                Text("Always Load Images From")
                Spacer()
                OnlyHereButton(names: [PreviewSettings.imageDomainsName])
            }
        } footer: {
            Text("""
            Other images on the internet load when you click them. Loading one tells its server that you’re reading \
            the file. A domain includes those inside it, as example.com does img.example.com.
            """)
            .foregroundStyle(.secondary)
        }
    }

    private func add() {
        guard ImageDomains.domain(in: newDomain) != nil else {
            isWrong = true
            return
        }
        change { $0.imageDomains.add(newDomain) }
        newDomain = ""
    }

    /// One that's chosen stays in the list on a Mac that doesn't have it.
    private var fontNames: [String] {
        let names = FontLibrary.shared.proseNames
        guard let chosen = preview.fontName, !names.contains(chosen) else {
            return names
        }
        return [chosen] + names
    }

    private func row(_ name: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            control()
            OnlyHereButton(names: [name])
        }
    }

    private func stepLineSpacing(isUp: Bool) {
        change { $0.lineSpacing = FontSettings.Choice.lineSpacing(after: $0.lineSpacing, isUp: isUp) }
    }

    private func change(_ change: (inout PreviewSettings) -> Void) {
        SettingsAlert.showIfNeeded(for: .settings) {
            try Settings.shared.changeDisplay { change(&$0.preview) }
        }
    }

    private func value<Value>(_ path: WritableKeyPath<PreviewSettings, Value>) -> Binding<Value> {
        Binding { preview[keyPath: path] } set: { new in change { $0[keyPath: path] = new } }
    }
}

private extension PreviewSettings.Width {
    var title: LocalizedStringKey {
        switch self {
        case .narrow: "Narrow"
        case .medium: "Medium"
        case .wide: "Wide"
        case .full: "Full Width"
        }
    }
}
#endif
