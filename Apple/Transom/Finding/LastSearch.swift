#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// What was last looked for, which the next file starts from.
final class LastSearch {
    /// How a search goes, apart from its text.
    enum Option: String, CaseIterable {
        case matchCase, wholeWords, regex
        /// This one is each editor's own.
        case selection
        /// Files that Git ignores. It's only for finding in all of a project's.
        case ignored
    }

    static let shared = LastSearch()

    var text = ""
    var replacement = ""
    var options: Set<Option> = []
    // The text other apps look for, and when it was last read.
    private var pasteboardCount = -1

    var query: transom.SearchQuery {
        transom.SearchQuery(
            text: std.string(text), matchesCase: options.contains(.matchCase),
            isWholeWords: options.contains(.wholeWords), isRegex: options.contains(.regex)
        )
    }

    /// Looks for a piece of a file, whatever is in it.
    func use(_ selected: String) {
        text = options.contains(.regex) ? NSRegularExpression.escapedPattern(for: selected) : selected
    }

    /// Takes what another app looked for since, as every Mac app does.
    func takeShared() {
        let pasteboard = NSPasteboard(name: .find)
        guard pasteboard.changeCount != pasteboardCount else {
            return
        }
        pasteboardCount = pasteboard.changeCount
        if let shared = pasteboard.string(forType: .string), !shared.isEmpty, !shared.contains(where: \.isNewline) {
            use(shared)
        }
    }

    func share() {
        guard !text.isEmpty, !options.contains(.regex) else {
            return
        }
        let pasteboard = NSPasteboard(name: .find)
        if pasteboard.string(forType: .string) != text {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }
        pasteboardCount = pasteboard.changeCount
    }
}
#endif
