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
        // What's there can change at any time, so the runner says whether a name is taken.
        for number in 1 ... CopyName.numbers {
            let copy = CopyName.name(for: path.lastPathComponent, number: number)
            do {
                let copying = FileDuplication(from: path, to: path.parentPath.appendingPathComponent(copy))
                let _: Nothing = try await client.request("files/duplicate", copying)
                return
            } catch let error as RunnerError where error.code == .alreadyExists {
                continue
            }
        }
        throw CopyName.allTaken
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
