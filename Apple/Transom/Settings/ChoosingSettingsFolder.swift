#if os(macOS)
import AppKit
import Observation

/// Has someone choose the folder for the settings, and asks what to keep when both it and this Mac have some.
@Observable
final class ChoosingSettingsFolder {
    private(set) var isWorking = false

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Use This Folder")
        panel.message = String(localized: "Choose where Transom keeps its settings, such as a folder in iCloud Drive.")
        panel.directoryURL = Settings.shared.folder.isShared ? Settings.shared.folder.url : nil
        work {
            guard await panel.shown() == .OK, let url = panel.url else {
                return
            }
            try await self.use(url)
        }
    }

    func stopSharing() {
        work {
            let answer = await self.ask(
                String(localized: "Keep the settings only on this Mac?"),
                String(localized: """
                This Mac keeps the settings it has now, and no longer follows the folder. The folder stays as it is \
                for your other devices.
                """),
                [String(localized: "Keep Only on This Mac"), String(localized: "Cancel")]
            )
            if answer == .alertFirstButtonReturn {
                try await Settings.shared.use(nil, bringingThese: true)
            }
        }
    }

    private func use(_ url: URL) async throws {
        var url = url
        var contents = try await Settings.shared.look(in: url)
        if !contents.hasSettings, contents.hasOtherThings {
            let answer = await ask(
                String(localized: "Make a folder for the settings in “\(url.lastPathComponent)”?"),
                String(localized: "Other things are kept there, and the settings are several files and folders."),
                [
                    String(localized: "Make a “Transom” Folder"), String(localized: "Use This Folder"),
                    String(localized: "Cancel"),
                ]
            )
            switch answer {
            case .alertFirstButtonReturn:
                url = url.appending(path: "Transom", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                contents = try await Settings.shared.look(in: url)
            case .alertSecondButtonReturn: break
            default: return
            }
        }
        guard let bringingThese = await isBringingThese(to: contents) else {
            return
        }
        try await Settings.shared.use(url, bringingThese: bringingThese)
    }

    /// Nil when someone would rather not choose the folder after all.
    private func isBringingThese(to contents: SettingsFolderContents) async -> Bool? {
        guard contents.hasSettings else {
            return true
        }
        guard Settings.shared.hasSettings, !contents.hasSameSettings else {
            return false
        }
        let answer = await ask(
            String(localized: "Which settings do you want to keep?"),
            String(localized: """
            The folder already has settings, and so does this Mac. If you keep this Mac’s, every device that uses the \
            folder gets them, and the ones they replace go to the Trash, where there is one.
            """),
            [
                String(localized: "Keep the Folder’s"), String(localized: "Keep This Mac’s"),
                String(localized: "Cancel"),
            ]
        )
        return switch answer {
        case .alertFirstButtonReturn: false
        case .alertSecondButtonReturn: true
        default: nil
        }
    }

    private func work(_ work: @escaping () async throws -> Void) {
        guard !isWorking else {
            return
        }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await work()
            } catch {
                FailureAlert.show(String(localized: "That folder can’t be used"), Self.text(for: error))
            }
        }
    }

    private static func text(for error: any Error) -> String {
        guard let unusable = error as? Settings.UnusableFolder else {
            return error.localizedDescription
        }
        if let file = unusable.file {
            return String(localized: """
            Its \(file.rawValue) isn’t valid JSON. Correct it or take it out, and then choose the folder again.
            """)
        }
        return switch unusable.problem {
        case .refused: String(localized: "Transom isn’t allowed to read everything in it.")
        case .notWritten: String(localized: "Transom can’t write in it.")
        default: String(localized: "It isn’t there any more.")
        }
    }

    private func ask(_ title: String, _ text: String, _ buttons: [String]) async -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for button in buttons {
            alert.addButton(withTitle: button)
        }
        guard let window = NSApp.keyWindow else {
            return alert.runModal()
        }
        return await alert.beginSheetModal(for: window)
    }
}

private extension NSOpenPanel {
    func shown() async -> NSApplication.ModalResponse {
        guard let window = NSApp.keyWindow else {
            return runModal()
        }
        return await beginSheetModal(for: window)
    }
}
#endif
