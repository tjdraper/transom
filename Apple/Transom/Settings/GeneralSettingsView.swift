#if os(macOS)
import AppKit
import SwiftUI

/// Where the settings are kept, and whether anything is wrong there.
struct GeneralSettingsView: View {
    @State private var choosing = ChoosingSettingsFolder()

    private var folder: SettingsFolder {
        Settings.shared.folder
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Settings are kept") {
                    if folder.isShared {
                        Text(verbatim: folder.url.shownPath)
                            .textSelection(.enabled)
                    } else {
                        Text("Only on this Mac")
                    }
                }
                problems
                HStack {
                    if choosing.isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Spacer()
                    Button("Show in Finder") {
                        NSApp.sendAction(#selector(AppDelegate.showSettingsFolder(_:)), to: nil, from: nil)
                    }
                    if folder.isShared {
                        Button("Keep Only on This Mac…") { choosing.stopSharing() }
                    }
                    Button("Choose Folder…") { choosing.choose() }
                }
                .disabled(choosing.isWorking)
            } header: {
                Text("Settings Folder")
            } footer: {
                Text("""
                Choose a folder in iCloud Drive or Dropbox, and choose it on your other devices too, to share \
                settings, shortcuts, themes, and fonts between them. Projects, paired runners, and keys are never in it.
                """)
                .foregroundStyle(.secondary)
            }
            if folder.isShared {
                Section {
                    sign("laptopcomputer.and.iphone", "Your devices share this one", .secondary)
                    sign("laptopcomputer", "Only this Mac has this value", .accentColor)
                } header: {
                    Text("Beside Each Setting")
                } footer: {
                    Text("Click either one to change it.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func sign(_ symbol: String, _ meaning: LocalizedStringKey, _ color: Color) -> some View {
        Label {
            Text(meaning)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
    }

    @ViewBuilder private var problems: some View {
        let found = Settings.shared.found
        if let problem = found.problem {
            warning(problem.text)
        }
        ForEach(SettingsFile.allCases.filter { found.files[$0] == .unreadable }, id: \.self) { file in
            warning(String(localized: """
            \(file.rawValue) isn’t valid JSON. Transom leaves it as it is, and uses the last settings it had. What you \
            change is kept on this Mac until you correct the file.
            """))
        }
        if found.isDownloading {
            Text("Some of the folder’s files are still on their way from the cloud.")
                .foregroundStyle(.secondary)
        }
    }

    private func warning(_ text: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

extension SettingsFolder.Problem {
    var text: String {
        switch self {
        case .notFound: String(localized: """
        The folder isn’t there right now. Transom uses the last settings it had, and what you change goes in the \
        folder once it’s back.
        """)
        case .refused: String(localized: """
        Transom isn’t allowed to read the folder. Look in System Settings, under Privacy & Security, in Files & \
        Folders. Until then, it uses the last settings it had.
        """)
        case .notWritten: String(localized: """
        What you change can’t be written to the folder. It’s kept on this Mac until it can.
        """)
        }
    }
}

extension URL {
    /// With the folder iCloud Drive is really in called what Finder calls it.
    var shownPath: String {
        let cloud = URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs")
            .path(percentEncoded: false)
        let path = path(percentEncoded: false)
        let trimmed = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        guard trimmed == cloud || trimmed.hasPrefix(cloud + "/") else {
            return (trimmed as NSString).abbreviatingWithTildeInPath
        }
        return String(localized: "iCloud Drive") + trimmed.dropFirst(cloud.count)
    }
}
#endif
