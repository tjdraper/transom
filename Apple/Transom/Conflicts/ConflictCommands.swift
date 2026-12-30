#if os(macOS)
import AppKit
import TransomCore
import TransomKit

extension OpenFile {
    /// The conflicts to settle next, if it has any.
    var settling: ConflictsToSettle? {
        ConflictsToSettle(in: status.state.conflicts)
    }

    /// Whether its file is gone from the disk, while its text is still here.
    var isDeleted: Bool {
        hasText && status.state.file == "missing"
    }
}

extension EditorWindowController {
    /// Whether a command about a conflict can run, or nil when it's about something else.
    func canSettle(_ item: NSMenuItem) -> Bool? {
        let tab = area.front
        let settling = tab?.file?.settling
        let names = settling.map(ConflictNames.init)
        switch item.action {
        case #selector(compareVersions(_:)):
            item.title = tab?.comparison == nil
                ? String(localized: "Compare Versions") : String(localized: "Stop Comparing Versions")
        case #selector(keepMine(_:)):
            item.title = names?.keepMine ?? String(localized: "Keep Mine")
        case #selector(useTheirs(_:)):
            item.title = names?.useTheirs ?? String(localized: "Use the File’s")
        case #selector(finishComparing(_:)):
            return tab?.comparison?.versions?.isAllChosen == true
        case #selector(goToLine(_:)) where tab?.comparison != nil:
            return false
        default:
            return canChoose(item, in: tab?.comparison)
        }
        return settling?.isComplete == true
    }

    private func canChoose(_ item: NSMenuItem, in comparison: ComparisonView?) -> Bool? {
        let choice: transom.ConflictChoice
        switch item.action {
        case #selector(chooseMine(_:)): choice = .Mine
        case #selector(chooseTheirs(_:)): choice = .Theirs
        case #selector(chooseBoth(_:)): choice = .Both
        default: return nil
        }
        item.state = comparison?.currentChoice == choice ? .on : .off
        return comparison?.currentChoice != nil && (choice != .Both || comparison?.canKeepBoth == true)
    }

    /// Shows both versions, or the editor again.
    @objc func compareVersions(_: Any?) {
        guard let tab = area.front else {
            return
        }
        if tab.comparison == nil {
            tab.startComparing()
        } else {
            tab.stopComparing()
        }
        tab.focus()
    }

    @objc func keepMine(_: Any?) {
        settle { client, link, settling in try await client.settle(settling.ids, in: link) }
    }

    @objc func useTheirs(_: Any?) {
        settle { client, link, settling in try await client.useOther(settling.ids, in: link) }
    }

    @objc func chooseMine(_: Any?) { area.front?.comparison?.choose(.Mine) }
    @objc func chooseTheirs(_: Any?) { area.front?.comparison?.choose(.Theirs) }
    @objc func chooseBoth(_: Any?) { area.front?.comparison?.choose(.Both) }

    @objc func finishComparing(_: Any?) {
        guard let versions = area.front?.comparison?.versions, versions.isAllChosen else {
            NSSound.beep()
            return
        }
        let (ids, changes, text) = (versions.settling.ids, versions.chosenChanges, versions.text)
        settle { client, link, _ in try await client.settle(ids, in: link, with: changes, madeTo: text) }
    }

    /// The change to the text arrives as one from another program does, so undo takes it back.
    private func settle(
        _ settling: @escaping (RunnerClient, DocumentLink, ConflictsToSettle) async throws -> Void
    ) {
        guard let tab = area.front, let file = tab.file, let link = file.link, let conflicts = file.settling,
              !file.isSettling else {
            NSSound.beep()
            return
        }
        file.commitComposing()
        file.isSettling = true
        Task { [client = project.runner.client] in
            defer { file.isSettling = false }
            do {
                try await settling(client, link, conflicts)
            } catch let error as RunnerError where error.code == .outOfDate {
                tab.comparison?.update()
                FailureAlert.show(
                    String(localized: "“\(file.path.lastPathComponent)” has changed again"),
                    String(localized: "Nothing was chosen yet. Look at what’s different now, and choose again."),
                    over: window
                )
            } catch {
                FailureAlert.show(
                    String(localized: "The conflict couldn’t be settled"), error, on: project.runner, over: window
                )
            }
        }
    }

    /// Says which files were left out of saving all. One notice for however many there are.
    func showConflicted(_ paths: [String]) {
        guard !paths.isEmpty else {
            return
        }
        let title = paths.count == 1
            ? String(localized: "“\(paths[0].lastPathComponent)” wasn’t saved")
            : String(localized: "\(paths.count) files weren’t saved")
        let mostNamed = 10
        var names = paths.prefix(mostNamed).map { $0.relative(to: project.project.path) }
        if paths.count > mostNamed {
            names.append(String(localized: "and \(paths.count - mostNamed) more"))
        }
        FailureAlert.show(title, String(localized: """
        The same lines were changed somewhere else too. Open what’s listed here, choose what to keep, and then save it.

        \(names.joined(separator: "\n"))
        """), over: window)
    }
}
#endif
