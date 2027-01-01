#if os(macOS)
import CxxStdlib
import TransomCore

extension transom.DocumentView {
    /// Makes curly quotes of what was just typed in a Markdown file, when the settings say to.
    func curlQuotes(typed text: std.string) {
        if Settings.shared.display.preview.curlsQuotes, text == std.string("\"") || text == std.string("'") {
            curlTypedQuotes()
        }
    }
}
#endif
