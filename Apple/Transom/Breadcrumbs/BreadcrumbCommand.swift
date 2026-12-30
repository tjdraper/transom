#if os(macOS)
import AppKit

extension EditorWindowController {
    /// Shows the bar for it when it's off, since that's where the keyboard goes.
    @objc func goToBreadcrumbs(_: Any?) {
        guard let part = area.front?.part else {
            return
        }
        if !Settings.shared.display[.breadcrumbs], let show = Command.withID("display.breadcrumbs") {
            NSApp.sendAction(show.action, to: nil, from: show.menuItem())
        }
        part.breadcrumbs.focus()
    }
}
#endif
