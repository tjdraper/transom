#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// A replacement in many files, which is undone in all of them as one step.
final class GroupReplacement {
    /// How many a runner can undo, as §11 of the spec says.
    private static let most = 20

    let request: ChangeTogether
    private unowned let project: OpenProject

    init(_ request: ChangeTogether, in project: OpenProject) {
        self.request = request
        self.project = project
        project.replacements.append(self)
        for old in project.replacements.dropLast(Self.most) {
            old.forget()
        }
    }

    /// Lets go of it, once it can't be undone any more or was never made.
    func forget() {
        project.undoManager.removeAllActions(withTarget: self)
        project.replacements.removeAll { $0 === self }
    }

    /// Whether changes that arrived in a file are this one's.
    func made(_ changes: [Change], to path: String) -> Bool {
        request.files.contains { $0.path.utf8.elementsEqual(path.utf8) && $0.changes == changes }
    }

    func includes(_ path: String) -> Bool {
        request.files.contains { $0.path.utf8.elementsEqual(path.utf8) }
    }

    func registerUndo() {
        project.undoManager.registerUndo(withTarget: self) { $0.undo() }
        project.undoManager.setActionName(String(localized: "Replace in Files"))
    }

    /// Puts every file back, and saves it, or changes none.
    func undo() {
        project.undoManager.removeAllActions(withTarget: self)
        Task { [project] in
            do {
                let _: ChangedTogether = try await project.runner.client.request(
                    "documents/undoTogether", ChangeGroup(groupID: request.groupID)
                )
                forget()
                ProjectWindows.shared.window(of: project)?.searchPanel?.search.searchAgain()
            } catch {
                failed(error)
            }
        }
    }

    private func failed(_ error: any Error) {
        let title = String(localized: "The replacement couldn’t be undone")
        if (error as? RunnerError)?.code == .notFound {
            forget()
            FailureAlert.show(title, error, on: project.runner)
            return
        }
        guard let outdated = (error as? RunnerError)?.outdatedPaths, let first = outdated.first else {
            // The same request can be sent again once the runner is back.
            registerUndo()
            FailureAlert.show(title, error, on: project.runner)
            return
        }
        forget()
        let text = outdated.count == 1
            ? String(localized: "“\(first.lastPathComponent)” has changed since, so every file was left as it is.")
            : String(localized: "\(outdated.count) files have changed since, so every file was left as it is.")
        FailureAlert.show(title, text)
    }

    /// Asks whether to undo it everywhere, for whoever undoes in one of its files.
    func askToUndo(in file: OpenFile, over window: NSWindow, onlyHere: @escaping () -> Void) {
        let others = request.files.count - 1
        let alert = NSAlert()
        alert.messageText = String(localized: "Undo the replacement in every file?")
        alert.informativeText = others == 1
            ? String(localized: "It changed “\(file.path.lastPathComponent)” and one other file.")
            : String(localized: "It changed “\(file.path.lastPathComponent)” and \(others) other files.")
        alert.addButton(withTitle: String(localized: "Undo in All Files"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        // It has nothing to undo by itself when it was opened after the replacement.
        if file.document.canUndo() {
            alert.addButton(withTitle: String(localized: "Only in This File"))
        }
        alert.beginSheetModal(for: window) { [self] response in
            switch response {
            case .alertFirstButtonReturn: undo()
            case .alertThirdButtonReturn: onlyHere()
            default: break
            }
        }
    }
}

extension EditorCanvas {
    /// Undoes the last change. When that was a replacement in many files, it asks whether to undo all of it.
    @objc func undo(_: Any?) {
        let onlyHere: () -> Void = { [weak self] in
            self?.edit { $0.undo() }
        }
        guard let replacement = file.lastReplacement, let window else {
            onlyHere()
            return
        }
        if replacement.request.files.count > 1 {
            replacement.askToUndo(in: file, over: window, onlyHere: onlyHere)
        } else {
            replacement.undo()
        }
    }
}
#endif
