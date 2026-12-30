#if os(macOS)
import CxxStdlib
import TransomCore
import TransomKit

/// Reads all of a file for what saving has to change in it.
nonisolated struct SaveReading: @unchecked Sendable {
    /// Safe to send, since nothing changes either one once it's made.
    struct Found: @unchecked Sendable {
        let scan: transom.SaveScan
        /// What to save it in, or empty to leave that as it is.
        let encoding: std.string
    }

    let text: DocumentText
    /// A copy, which nothing else has.
    let settings: transom.EditorConfigSettings
    let encoding: String

    func done() -> Found {
        Found(
            scan: transom.SaveScan.of(text.rope, settings.saveRules()),
            encoding: settings.encodingToSaveIn(text.rope, std.string(encoding))
        )
    }

    @concurrent
    func doneApart() async -> Found {
        done()
    }
}
#endif
