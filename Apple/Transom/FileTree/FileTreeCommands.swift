#if os(macOS)
import AppKit
import TransomKit

/// What the tree's commands do. They reach it through the responder chain, while the tree has the
/// keyboard.
extension FileTreePane: NSMenuItemValidation {
    private var operations: FileOperations {
        FileOperations(project: project)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let chosen = chosen
        let isConnected = project.runner.isConnected
        return switch item.action {
        case #selector(openChosen(_:)): chosen.contains(where: \.isUsable)
        case #selector(newFile(_:)), #selector(newFolder(_:)): isConnected
        case #selector(renameFile(_:)): isConnected && chosen.count == 1 && chosen[0].isUsable
        case #selector(paste(_:)): isConnected && IncomingFiles.areOn(.general)
        case #selector(copy(_:)): !chosen.isEmpty && chosen.allSatisfy(\.isUsable)
        case #selector(duplicateFile(_:)), #selector(moveToTrash(_:)), #selector(saveCopy(_:)):
            isConnected && !chosen.isEmpty && chosen.allSatisfy(\.isUsable)
        case #selector(showInFinder(_:)): project.runner.isThisMac && !chosen.isEmpty
        case #selector(copyPath(_:)), #selector(copyRelativePath(_:)): !chosen.isEmpty
        default: true
        }
    }

    @objc func openChosen(_: Any?) {
        openSelected()
    }

    @objc func newFile(_: Any?) {
        create(isFolder: false)
    }

    @objc func newFolder(_: Any?) {
        create(isFolder: true)
    }

    private func create(isFolder: Bool) {
        let folder = chosenFolder
        let place = folder == root.path ? project.project.name : folder.relative(to: root.path)
        let title = isFolder
            ? String(localized: "New Folder in “\(place)”") : String(localized: "New File in “\(place)”")
        NamePrompt.ask(title, over: view.window) { [self] name in
            let path = folder.appendingPathComponent(name)
            run(String(localized: "“\(name)” couldn’t be created")) { [self] in
                try await operations.create(path, isFolder: isFolder)
                if !isFolder {
                    ProjectWindows.shared.open(path, in: project)
                }
                reveal(path)
            }
        }
    }

    @objc func renameFile(_: Any?) {
        guard let item = chosen.first else {
            return
        }
        let row = outline.row(forItem: item)
        guard row >= 0, let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? FileTreeCell,
              let field = cell.textField else {
            return
        }
        cell.isRenaming = true
        field.delegate = self
        view.window?.makeFirstResponder(field)
        // The name without its extension, as Finder selects it.
        let stem = item.isFolder ? item.name : (item.name as NSString).deletingPathExtension
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
    }

    @objc func duplicateFile(_: Any?) {
        let items = chosen
        run(String(localized: "Not everything could be duplicated")) { [self] in
            for item in items {
                try await operations.duplicate(item.path)
            }
        }
    }

    @objc func moveToTrash(_: Any?) {
        delete(outermost(chosen).map(\.path), permanently: false)
    }

    private func delete(_ paths: [String], permanently: Bool) {
        run(String(localized: "Not everything could be deleted")) { [self] in
            do {
                let left = try await operations.delete(paths, permanently: permanently)
                let withoutTrash = left.filter { $0.error?.code == .noTrash }.map(\.path)
                if !withoutTrash.isEmpty {
                    askToDeletePermanently(withoutTrash)
                }
                for file in left where file.error?.code == .notFound {
                    await project.folders.gone(file.path)
                }
                if let error = left.compactMap(\.error).first(where: { ![.noTrash, .notFound].contains($0.code) }) {
                    throw error
                }
            } catch let error as RunnerError where error.code == .noTrash {
                askToDeletePermanently(paths)
            }
        }
    }

    private func askToDeletePermanently(_ paths: [String]) {
        guard let window = view.window else {
            return
        }
        let alert = NSAlert()
        alert.messageText = paths.count == 1
            ? String(localized: "Delete “\(paths[0].lastPathComponent)” permanently?")
            : String(localized: "Delete \(paths.count) items permanently?")
        alert.informativeText = String(
            localized: "There’s no trash for this on \(project.runner.name), so you can’t get it back."
        )
        alert.addButton(withTitle: String(localized: "Delete")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.beginSheetModal(for: window) { [self] response in
            if response == .alertFirstButtonReturn {
                delete(paths, permanently: true)
            }
        }
    }

    @objc func showInFinder(_: Any?) {
        NSWorkspace.shared.activateFileViewerSelecting(chosen.map { URL(filePath: $0.path) })
    }

    /// The files themselves. On this Mac, other apps can paste them too.
    @objc func copy(_: Any?) {
        let items = outermost(chosen)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(items.map { $0.pasteboardItem(on: project.runner) })
    }

    @objc func paste(_: Any?) {
        if !take(.general, into: chosenFolder) {
            NSSound.beep()
        }
    }

    @objc func copyPath(_: Any?) {
        copyText(chosen.map(\.path))
    }

    @objc func copyRelativePath(_: Any?) {
        copyText(chosen.map { $0.path.relative(to: root.path) })
    }

    private func copyText(_ paths: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    func run(_ failureTitle: String, _ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
            } catch {
                FailureAlert.show(failureTitle, error, on: project.runner, over: view.window)
            }
        }
    }
}

extension FileTreePane: NSTextFieldDelegate {
    func control(_ control: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else {
            return false
        }
        control.abortEditing()
        endRenaming(control as? NSTextField, renames: false)
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        endRenaming(notification.object as? NSTextField, renames: true)
    }

    private func endRenaming(_ field: NSTextField?, renames: Bool) {
        guard let field, field.isEditable else {
            return
        }
        (field.superview as? FileTreeCell)?.isRenaming = false
        field.delegate = nil
        let row = outline.row(for: field)
        guard row >= 0, let item = outline.item(atRow: row) as? TreeItem else {
            return
        }
        let name = field.stringValue
        // The tree changes once the runner says the file has.
        field.stringValue = item.name
        view.window?.makeFirstResponder(outline)
        guard renames, name != item.name else {
            return
        }
        guard FileName.isUsable(name) else {
            NSSound.beep()
            return
        }
        let destination = item.path.parentPath.appendingPathComponent(name)
        run(String(localized: "“\(item.name)” couldn’t be renamed")) { [self] in
            try await operations.move(item.path, to: destination)
            reveal(destination)
        }
    }
}

nonisolated enum FileName {
    /// Whether it's the name of one thing in a folder, and not a way out of it.
    static func isUsable(_ name: String) -> Bool {
        !name.isEmpty && !name.utf8.contains(UInt8(ascii: "/")) && !name.utf8.contains(0) && name != "." && name != ".."
    }
}

/// Asks for the name of a new file, which can have folders in front of it.
enum NamePrompt {
    static func ask(_ title: String, over window: NSWindow?, then use: @escaping (String) -> Void) {
        guard let window else {
            return
        }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = String(localized: "Name")
        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Create"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard response == .alertFirstButtonReturn, !name.isEmpty else {
                return
            }
            let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard parts.allSatisfy(FileName.isUsable) else {
                FailureAlert.show(
                    String(localized: "That name can’t be used"),
                    String(localized: "Each part has to be a name, and not “.” or “..”."), over: window
                )
                return
            }
            use(name)
        }
    }
}
#endif
