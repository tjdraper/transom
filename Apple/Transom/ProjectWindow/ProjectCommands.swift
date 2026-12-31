#if os(macOS)
import AppKit
import TransomKit

/// What the commands about the project, and about where a file is in it, do.
extension EditorWindowController {
    @objc func showProjectWindow(_: Any?) {
        ProjectWindows.shared.window(of: project)?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func focusFileTree(_: Any?) {
        showProjectWindow(nil)
        ProjectWindows.shared.window(of: project)?.split.focusTree()
    }

    @objc func revealOpenFile(_ sender: Any?) {
        guard let tab = tab(for: sender) else {
            return
        }
        focusFileTree(nil)
        ProjectWindows.shared.window(of: project)?.split.pane.reveal(tab.path)
    }

    @objc func copyPath(_ sender: Any?) {
        copy(tab(for: sender)?.path)
    }

    @objc func copyRelativePath(_ sender: Any?) {
        copy(tab(for: sender)?.path.relative(to: project.project.path))
    }

    private func copy(_ path: String?) {
        guard let path else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }
}
#endif
