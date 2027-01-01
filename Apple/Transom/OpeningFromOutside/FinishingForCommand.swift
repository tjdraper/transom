#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// A file that a command waits for, such as Git for a commit's message. The command goes on with the file as it
/// is on the disk, so what's unsaved is asked about before the last tab closes. Other files close without a
/// question, since their edits are kept.
extension OpenFile {
    func needsDecision(closing closed: [FileTab]) -> Bool {
        !commands.isEmpty && isUnsaved && !isDecided
            // Nobody has to look at a search's results to be done with a file.
            && tabs.allSatisfy { tab in tab.part is SearchPreview || closed.contains { $0 === tab } }
    }

    /// Asks whether to save, unless that's automatic, and does it. False when the file has to stay open.
    func decideUnsaved(over window: NSWindow?) async -> Bool {
        let isAutomatic = automaticSaving.isPossible
        // Another question is there already.
        guard isAutomatic || window?.attachedSheet == nil else {
            NSSound.beep()
            return false
        }
        let name = path.lastPathComponent
        let response = isAutomatic ? .alertFirstButtonReturn : await Self.askToSave(name, over: window)
        do {
            switch response {
            case .alertFirstButtonReturn:
                if let save = await prepareToSave(for: isAutomatic ? .Left : .Asked) {
                    try await runner.client.saveNow(save)
                }
            case .alertThirdButtonReturn:
                if let link {
                    commitComposing()
                    try await runner.client.revert(link)
                }
            default:
                return false
            }
        } catch let error as RunnerError where error.code == .hasConflicts {
            FailureAlert.show(
                String(localized: "“\(name)” wasn’t saved"),
                String(localized: "The same lines were changed somewhere else too. Choose what to keep first."),
                over: window
            )
            return false
        } catch {
            FailureAlert.show(
                response == .alertFirstButtonReturn
                    ? String(localized: "“\(name)” couldn’t be saved")
                    : String(localized: "The changes to “\(name)” couldn’t be thrown away"),
                error, on: runner, over: window
            )
            return false
        }
        isDecided = true
        return true
    }

    private static func askToSave(_ name: String, over window: NSWindow?) async -> NSApplication.ModalResponse {
        window?.makeKeyAndOrderFront(nil)
        let alert = savingQuestion(about: name)
        guard let window else {
            return alert.runModal()
        }
        return await alert.beginSheetModal(for: window)
    }

    private static func savingQuestion(about name: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "Do you want to save the changes you made to “\(name)”?")
        alert.informativeText = String(localized: """
        A command is waiting for this file, and goes on with it as it’s saved.
        """)
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let discard = alert.addButton(withTitle: String(localized: "Don’t Save"))
        discard.hasDestructiveAction = true
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        return alert
    }

    /// Lets the commands go on, now that nothing shows the file.
    func tellCommands() {
        let told = commands
        commands = []
        for id in told {
            Task { [client = runner.client] in
                await Self.tellClosed(id, client)
            }
        }
    }

    /// The same, before the app quits, which would otherwise look as if nobody had finished with the file.
    func tellCommandsBeforeQuitting() async {
        let told = commands
        commands = []
        for id in told {
            await Self.tellClosed(id, runner.client)
        }
    }

    private nonisolated static func tellClosed(_ id: String, _ client: RunnerClient) async {
        // It's refused when the command has stopped waiting, and then there's nobody to tell.
        let _: Nothing? = try? await client.request("open/close", OpenRequestReference(id: id))
    }

    func forgetCommands() {
        commands = []
    }
}

extension EditorArea {
    /// Whether closing a tab has to wait for an answer, after which it's closed.
    func asksAboutUnsaved(in tab: FileTab) -> Bool {
        guard let file = tab.file, file.needsDecision(closing: [tab]) else {
            return false
        }
        Task {
            if await file.decideUnsaved(over: view.window) {
                close(tab)
            }
        }
        return true
    }
}
#endif
