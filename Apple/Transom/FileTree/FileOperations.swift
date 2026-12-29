#if os(macOS)
import AppKit
import TransomKit

/// Creates, renames, moves, copies, and deletes a project's files, on its runner.
struct FileOperations {
    let project: OpenProject

    private var client: RunnerClient {
        project.runner.client
    }

    func create(_ path: String, isFolder: Bool) async throws {
        let _: Nothing = try await client.request("files/create", FileCreation(path: path, isFolder: isFolder))
    }

    func duplicate(_ path: String) async throws {
        let name = path.lastPathComponent
        let fileExtension = (name as NSString).pathExtension
        let stem = fileExtension.isEmpty || name.hasPrefix(".") ? name : (name as NSString).deletingPathExtension
        let suffix = stem == name ? "" : "." + fileExtension
        let folder = path.parentPath
        // What's there can change at any time, so the runner says whether a name is taken.
        for number in 1 ... 100 {
            let copy = stem + (number == 1 ? " copy" : " copy \(number)") + suffix
            do {
                let move = FileMove(from: path, to: folder.appendingPathComponent(copy))
                let _: Nothing = try await client.request("files/duplicate", move)
                return
            } catch let error as RunnerError where error.code == .alreadyExists {
                continue
            }
        }
        throw RunnerError(code: .alreadyExists, message: String(localized: "There are too many copies already."))
    }

    /// Moves or renames a file, which can be undone.
    func move(_ path: String, to destination: String) async throws {
        let _: Nothing = try await client.request("files/move", FileMove(from: path, to: destination))
        ProjectWindows.shared.moved(path, to: destination, on: project.runner)
        let isRename = path.parentPath == destination.parentPath
        project.undoManager.registerUndo(withTarget: project) { project in
            Task {
                do {
                    try await FileOperations(project: project).move(destination, to: path)
                } catch {
                    FailureAlert.show(String(localized: "“\(path.lastPathComponent)” couldn’t be put back"), error)
                }
            }
        }
        project.undoManager.setActionName(isRename ? String(localized: "Rename") : String(localized: "Move"))
    }

    /// Moves files to the trash, and gives those that are still there.
    func delete(_ paths: [String], permanently: Bool = false) async throws -> [FileOutcomes.Outcome] {
        let deletion = FileDeletion(paths: paths, permanently: permanently)
        let outcomes: FileOutcomes = try await client.request("files/delete", deletion)
        return outcomes.files.filter { $0.error != nil }
    }
}

enum FailureAlert {
    static func show(_ title: String, _ error: any Error, over window: NSWindow? = nil) {
        show(title, FailureText.text(for: error), over: window)
    }

    static func show(_ title: String, _ text: String, over window: NSWindow? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        if let window = window ?? NSApp.keyWindow {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
#endif
