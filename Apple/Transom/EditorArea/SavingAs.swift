#if os(macOS)
import AppKit
import SwiftUI
import TransomKit

extension EditorWindowController {
    /// Saves a file under another name, or in another folder of its runner's. Its tabs then show that one.
    @objc func saveAs(_ sender: Any?) {
        guard let file = tab(for: sender)?.file, file.isReady, let window, canSave() else {
            return
        }
        guard workspace.runner.isThisMac else {
            let purpose = RemoteFolderPicker.Purpose.saving(
                name: file.path.lastPathComponent,
                folder: folderToSave(file) ?? workspace.runner.setup?.home ?? "/"
            )
            let picker = RemoteFolderPicker(runner: workspace.runner, purpose: purpose) { [weak self] chosen in
                window.attachedSheet.map(window.endSheet)
                if let chosen {
                    self?.save(file, as: chosen.path, mayReplace: false)
                }
            }
            window.beginSheet(NSWindow(contentViewController: NSHostingController(rootView: picker)))
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.path.lastPathComponent
        // Without one, it starts where something was saved last.
        panel.directoryURL = folderToSave(file).map { URL(filePath: $0) }
        // The runner writes the file, and knows nothing of tags.
        panel.showsTagField = false
        panel.showsHiddenFiles = file.path.lastPathComponent.hasPrefix(".")
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url {
                // The panel has asked before giving the name of a file that's there.
                self?.save(file, as: url.path(percentEncoded: false), mayReplace: true)
            }
        }
    }

    /// Where the file is, or the project's folder for a scratch file, if it's in a project's window.
    private func folderToSave(_ file: OpenFile) -> String? {
        file.isScratch ? workspace.openProject?.project.path : file.path.parentPath
    }

    private func save(_ file: OpenFile, as path: String, mayReplace: Bool) {
        guard path != file.path else {
            Task { [client = workspace.runner.client] in
                await client.save([file.prepareToSave()].compactMap(\.self))
            }
            return
        }
        Task {
            guard let save = await file.prepareToSave() else {
                return
            }
            do {
                try await self.save(save, as: path, mayReplace: mayReplace)
            } catch {
                FailureAlert.show(
                    String(localized: "“\(path.lastPathComponent)” couldn’t be saved"), error,
                    on: workspace.runner, over: window
                )
            }
        }
    }

    /// Replaces only what was there when a person said to.
    private func save(_ save: DocumentToSave, as path: String, mayReplace: Bool) async throws {
        let client = workspace.runner.client
        do {
            try await client.save(save, as: path)
        } catch let error as RunnerError where error.code == .alreadyExists {
            let there: FileDetails = try await client.request("files/look", PathReference(path: path))
            guard there.kind == "file", let revision = there.revision else {
                throw error
            }
            if mayReplace || isReplacing(path) {
                try await client.save(save, as: path, replacing: revision)
            }
        }
    }

    private func isReplacing(_ path: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Replace “\(path.lastPathComponent)”?")
        alert.informativeText = String(
            localized: "There’s already a file with that name in “\(path.parentPath.lastPathComponent)”."
        )
        alert.addButton(withTitle: String(localized: "Replace")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }
}
#endif
