#if os(macOS)
import AppKit

/// The system's own About panel, with the licenses of the software that's in the app.
enum AboutPanel {
    static func show() {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        if let notices {
            options[.credits] = NSAttributedString(string: notices, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    static var notices: String? {
        Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}
#endif
