#if os(macOS)
import SwiftUI

/// How files look in the editor, and whether they save by themselves. The commands in the View menu change the same
/// settings.
struct EditorSettingsView: View {
    private static let invisibles: [DisplaySettings.Invisibles] = [.always, .selection, .never]

    private var display: DisplaySettings {
        Settings.shared.display
    }

    var body: some View {
        Form {
            Section {
                toggle(.wrapLines)
                toggle(.lineNumbers)
                toggle(.currentLine)
                toggle(.indentGuides)
                row(DisplaySettings.invisiblesName) {
                    Picker("Show tabs, spaces, and returns", selection: value(\.invisibles)) {
                        ForEach(Self.invisibles, id: \.self) { choice in
                            Text(verbatim: Command.withID("invisibles.\(choice.rawValue)")?.title ?? "")
                        }
                    }
                }
            }
            Section {
                toggle(.ruler)
                row(DisplaySettings.rulerColumnName) {
                    TextField("Ruler’s column", value: rulerColumn, format: .number.grouping(.never))
                        .disabled(!display[.ruler])
                }
            } footer: {
                Text("A file whose .editorconfig has a longest line has its ruler there.")
                    .foregroundStyle(.secondary)
            }
            Section {
                toggle(.breadcrumbs)
                toggle(.tabShortcuts)
                toggle(.followOpenFile)
                toggle(.scrollsTogether)
            }
            Section {
                toggle(.savesAutomatically)
            } footer: {
                Text("""
                Saves a file when you pause in typing, and when you go to another tab, window, or app. A file with a \
                conflict, or that was deleted, waits for you.
                """)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func toggle(_ option: DisplaySettings.Option) -> some View {
        row(option.rawValue) {
            Toggle(isOn: value(\.[option])) {
                Text(verbatim: Command.withID(option.commandID)?.title ?? "")
            }
        }
    }

    private func row(_ name: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            control()
            OnlyHereButton(names: [name])
        }
    }

    private var rulerColumn: Binding<Int> {
        let column = value(\.rulerColumn)
        return Binding { column.wrappedValue } set: { new in
            column.wrappedValue = min(
                max(new, DisplaySettings.rulerColumns.lowerBound), DisplaySettings.rulerColumns.upperBound
            )
        }
    }

    private func value<Value>(_ path: WritableKeyPath<DisplaySettings, Value>) -> Binding<Value> {
        Binding { display[keyPath: path] } set: { new in
            let wasFollowing = display[.followOpenFile]
            SettingsAlert.showIfNeeded(for: .settings) {
                try Settings.shared.changeDisplay { $0[keyPath: path] = new }
            }
            if !wasFollowing {
                ProjectWindows.shared.followOpenFiles()
            }
        }
    }
}

private extension DisplaySettings.Option {
    var commandID: String {
        self == .followOpenFile ? rawValue : "display.\(rawValue)"
    }
}
#endif
