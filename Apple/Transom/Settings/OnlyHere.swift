#if os(macOS)
import SwiftUI

/// Whether a setting has a value of its own on this Mac, or the one in the folder that other devices share. It's
/// there only when there's such a folder.
struct OnlyHereButton: View {
    private let names: [String]
    private let file: SettingsFile

    /// `names` are what the file calls the settings that go together here.
    init(names: [String], in file: SettingsFile = .settings) {
        self.names = names
        self.file = file
    }

    private var isOnlyHere: Bool {
        names.contains { Settings.shared.isOnlyHere($0, in: file) }
    }

    var body: some View {
        if Settings.shared.folder.isShared {
            Menu {
                OnlyHereToggle(names: names, in: file)
            } label: {
                Image(systemName: isOnlyHere ? "laptopcomputer" : "laptopcomputer.and.iphone")
                    .foregroundStyle(isOnlyHere ? Color.accentColor : .secondary)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(isOnlyHere ? "Only this Mac has this value" : "Shared by every device that uses the settings folder")
            .accessibilityLabel(isOnlyHere ? "Only this Mac has this value" : "Shared with your other devices")
        }
    }
}

struct OnlyHereToggle: View {
    private let names: [String]
    private let file: SettingsFile

    init(names: [String], in file: SettingsFile = .settings) {
        self.names = names
        self.file = file
    }

    var body: some View {
        Toggle("Only on This Mac", isOn: Binding {
            names.contains { Settings.shared.isOnlyHere($0, in: file) }
        } set: { isOnlyHere in
            SettingsAlert.showIfNeeded(for: file) {
                try Settings.shared.setOnlyHere(isOnlyHere, names, in: file)
            }
        })
    }
}
#endif
