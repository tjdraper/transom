#if os(macOS)
import AppKit
import TransomKit

/// Says that something didn't work, over the window it was in.
enum FailureAlert {
    /// One that comes from a runner too old for what was asked offers to restart it, where that brings the newer one.
    static func show(_ title: String, _ error: any Error, on runner: Runner?, over window: NSWindow? = nil) {
        guard let runner, runner.isThisMac, FailureText.isRunnerTooOld(error),
              let runners = (NSApp.delegate as? AppDelegate)?.runners, runners.canRestartThisMac else {
            show(title, FailureText.text(for: error, on: runner), over: window)
            return
        }
        let alert = alert(title, String(localized: """
        This Mac’s runner is from an older copy of Transom, and doesn’t know how to do this. Restart it, and then \
        try again. Unsaved edits are kept.
        """))
        alert.addButton(withTitle: String(localized: "Restart Runner"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        present(alert, over: window) { response in
            if response == .alertFirstButtonReturn {
                runners.restartThisMac()
            }
        }
    }

    static func show(_ title: String, _ text: String, over window: NSWindow? = nil) {
        present(alert(title, text), over: window)
    }

    private static func alert(_ title: String, _ text: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        return alert
    }

    private static func present(
        _ alert: NSAlert, over window: NSWindow?, then done: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        if let window = window ?? NSApp.keyWindow {
            alert.beginSheetModal(for: window, completionHandler: done)
        } else {
            let response = alert.runModal()
            done?(response)
        }
    }
}
#endif
