#if os(macOS)
import Foundation
import TransomKit

/// What to look for in a project, as it's typed in the search panel.
struct SearchSettings: Equatable {
    var text = ""
    var replacement = ""
    var isReplacing = false
    var options: Set<LastSearch.Option> = []
    /// Patterns as `.gitignore` writes them, with commas between them.
    var included = ""
    var excluded = ""

    static let options: [LastSearch.Option] = [.matchCase, .wholeWords, .regex, .ignored]

    /// Looks for a piece of a file, whatever is in it.
    mutating func look(for selected: String) {
        text = options.contains(.regex) ? NSRegularExpression.escapedPattern(for: selected) : selected
    }

    /// Looks only in some folders, given by their paths in the project. An empty path is all of it.
    mutating func look(in folders: [String]) {
        var patterns: [String] = []
        for folder in folders {
            let pattern = Self.pattern(for: folder)
            if !patterns.contains(pattern) {
                patterns.append(pattern)
            }
        }
        included = folders.contains("") ? "" : patterns.joined(separator: ", ")
    }

    /// The slash at the start keeps it from matching folders of that name elsewhere.
    private static func pattern(for folder: String) -> String {
        let escaped = folder.map { character in
            switch character {
            case "*", "?", "[", "\\": "\\\(character)"
            // A comma would start another pattern, and this matches any one character.
            case ",": "?"
            default: String(character)
            }
        }
        return "/\(escaped.joined())/"
    }

    /// Nil when there's nothing to look for.
    func search(in projectID: String) -> TextSearch? {
        guard !text.isEmpty else {
            return nil
        }
        var search = TextSearch(projectID: projectID, query: text)
        search.matchCase = options.contains(.matchCase)
        search.wholeWords = options.contains(.wholeWords)
        search.regex = options.contains(.regex)
        search.includeIgnored = options.contains(.ignored)
        search.include = Self.patterns(in: included)
        search.exclude = Self.patterns(in: excluded)
        search.replacement = isReplacing ? replacement : nil
        return search
    }

    private static func patterns(in typed: String) -> [String] {
        typed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
#endif
