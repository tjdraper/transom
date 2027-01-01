#if os(macOS)
import AppKit
import TransomKit

/// What the commands about scratch files do. One is text in no file, which its runner keeps until it's saved as a
/// file or deleted.
extension EditorWindowController {
    private static let needingAFileOnDisk: Set<Selector> = [
        #selector(copyPath(_:)), #selector(copyRelativePath(_:)), #selector(openElsewhere(_:)),
        #selector(revealOpenFile(_:)), #selector(readAgain(_:)), #selector(openProjectOfFile(_:)),
    ]

    /// Whether a command can run as far as a tab's file being a scratch file goes, or nil when that doesn't matter.
    func canUseScratch(_ action: Selector, _ tab: FileTab?) -> Bool? {
        if action == #selector(deleteScratchFile(_:)) {
            return tab?.isScratch == true && tab?.file?.isReady == true
        }
        return tab?.isScratch == true && Self.needingAFileOnDisk.contains(action) ? false : nil
    }

    @objc func newScratchFile(_: Any?) {
        ScratchFiles.make(on: workspace.runner, over: window) { [weak self] path in
            guard let self else {
                return
            }
            window?.makeKeyAndOrderFront(nil)
            area.open(path)
        }
    }

    /// Asks first, since there's no way back.
    @objc func deleteScratchFile(_ sender: Any?) {
        guard let file = tab(for: sender)?.file, file.isScratch, let window, canSave() else {
            return
        }
        guard file.size > 0 else {
            ScratchFiles.delete(file, over: window)
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete “\(file.path.lastPathComponent)”?")
        alert.informativeText = String(localized: "It isn’t saved anywhere else. You can’t undo this.")
        alert.addButton(withTitle: String(localized: "Delete")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                ScratchFiles.delete(file, over: window)
            }
        }
    }
}

extension AppDelegate {
    /// For when no window with files is in front.
    @objc func newScratchFile(_: Any?) {
        ScratchFiles.make(on: runners.thisMac, over: nil) { [runners] path in
            ProjectWindows.shared.openLoose(path, on: runners.thisMac)
        }
    }
}
#endif
