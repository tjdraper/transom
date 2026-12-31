#if os(macOS)
import Foundation
import TransomKit

/// One match. It stays with its text as the file is edited.
final class SearchMatch {
    /// As the search gave it, which is what a replacement has to be made to.
    fileprivate(set) var found: TextMatch
    /// Where it is now, with the line it's on.
    fileprivate(set) var now: TextMatch
    /// Whether it's one to replace.
    var isChosen = true

    init(_ found: TextMatch) {
        self.found = found
        now = found
    }
}

/// A file with matches in it.
final class SearchedFile {
    let path: String
    let relativePath: String
    /// Which text the matches were found in.
    fileprivate(set) var source: FoundText
    fileprivate(set) var matches: [SearchMatch] = []
    var isExpanded = true

    init(_ found: FoundText, relativePath: String) {
        path = found.path
        self.relativePath = relativePath
        source = FoundText(
            path: found.path, revision: found.revision, documentID: found.documentID, version: found.version,
            matches: []
        )
    }

    /// Nil when only some of its matches are chosen.
    var isChosen: Bool? {
        let count = matches.count { $0.isChosen }
        return count == 0 ? false : (count == matches.count ? true : nil)
    }

    func choose(_ isChosen: Bool) {
        for match in matches {
            match.isChosen = isChosen
        }
    }

    /// Moves the matches along with their text.
    func follow(_ changes: [Change]) {
        let map = OffsetMap(changes)
        for match in matches {
            match.now = match.now.moved(by: map)
        }
    }

    /// Takes where the matches are, and what their lines say, from the text itself.
    func read(_ read: (TextMatch) -> TextMatch) {
        for match in matches {
            match.now = read(match.now)
        }
    }
}

private extension TextMatch {
    func moved(by map: OffsetMap) -> TextMatch {
        TextMatch(
            start: map.after(start), end: max(map.end(end), map.after(start)), line: line,
            lineStart: map.before(lineStart), text: text, replacement: replacement
        )
    }
}

/// What a search found, by file.
final class SearchResults {
    enum Row {
        case file(SearchedFile)
        case match(SearchMatch, SearchedFile)

        /// What stays the same as rows come and go.
        var id: ObjectIdentifier {
            switch self {
            case let .file(file): ObjectIdentifier(file)
            case let .match(match, _): ObjectIdentifier(match)
            }
        }

        var file: SearchedFile {
            switch self {
            case let .file(file), let .match(_, file): file
            }
        }

        var match: SearchMatch? {
            if case let .match(match, _) = self {
                return match
            }
            return nil
        }
    }

    /// Matches that weren't to be replaced, by what a new search for the same can know them by.
    typealias LeftOut = Set<[String]>

    private let root: String
    private let leftOut: LeftOut
    /// In the order of their paths.
    private(set) var files: [SearchedFile] = []
    // By the bytes of its path, since Linux takes two ways of writing a letter as two files.
    private var byPath: [[UInt8]: SearchedFile] = [:]
    private var knownRows: [Row]?

    init(inProjectAt root: String, leavingOut leftOut: LeftOut = []) {
        self.root = root
        self.leftOut = leftOut
    }

    // MARK: Counting

    var matchCount: Int {
        files.reduce(0) { $0 + $1.matches.count }
    }

    var chosen: (matches: Int, files: Int) {
        files.reduce((0, 0)) { sum, file in
            let count = file.matches.count { $0.isChosen }
            return (sum.0 + count, sum.1 + (count > 0 ? 1 : 0))
        }
    }

    func file(at path: String) -> SearchedFile? {
        byPath[Array(path.utf8)]
    }

    // MARK: What's found

    func add(_ found: [FoundText]) {
        knownRows = nil
        for part in found {
            let file = file(at: part.path) ?? insert(part)
            file.matches += part.matches.map(SearchMatch.init)
            if !leftOut.isEmpty {
                leaveOut(in: file)
            }
        }
    }

    private func insert(_ found: FoundText) -> SearchedFile {
        let file = SearchedFile(found, relativePath: found.path.relative(to: root))
        var low = 0
        var high = files.count
        while low < high {
            let middle = (low + high) / 2
            if files[middle].relativePath.localizedStandardCompare(file.relativePath) == .orderedAscending {
                low = middle + 1
            } else {
                high = middle
            }
        }
        files.insert(file, at: low)
        byPath[Array(file.path.utf8)] = file
        return file
    }

    var leavingOut: LeftOut {
        var all: LeftOut = []
        for file in files {
            for (match, name) in Self.names(in: file) where !match.isChosen {
                all.insert(name)
            }
        }
        return all
    }

    private func leaveOut(in file: SearchedFile) {
        for (match, name) in Self.names(in: file) where leftOut.contains(name) {
            match.isChosen = false
        }
    }

    /// Its line's text, and how many like it are before it in the file.
    private static func names(in file: SearchedFile) -> [(SearchMatch, [String])] {
        var counts: [String: Int] = [:]
        return file.matches.map { match in
            let line = match.now.text
            counts[line, default: 0] += 1
            return (match, [file.path, line, "\(counts[line] ?? 0)"])
        }
    }

    // MARK: Rows

    /// Each file, with its matches after it while it's expanded.
    var rows: [Row] {
        if let knownRows {
            return knownRows
        }
        let rows = files.flatMap { file in
            [.file(file)] + (file.isExpanded ? file.matches.map { Row.match($0, file) } : [])
        }
        knownRows = rows
        return rows
    }

    func expand(_ file: SearchedFile, _ isExpanded: Bool) {
        file.isExpanded = isExpanded
        knownRows = nil
    }

    /// The match after a row, or before it, starting over at the end. Its file is expanded.
    func neighbor(of row: Row?, _ step: Int) -> Row? {
        let all = files.flatMap { file in file.matches.map { ($0, file) } }
        guard !all.isEmpty else {
            return nil
        }
        let index: Int
        switch row {
        case nil:
            index = step > 0 ? 0 : all.count - 1
        case let .file(file):
            let first = all.firstIndex { $0.1 === file } ?? 0
            index = step > 0 ? first : first - 1
        case let .match(match, _):
            index = (all.firstIndex { $0.0 === match } ?? 0) + step
        }
        let (match, file) = all[(index + all.count) % all.count]
        if !file.isExpanded {
            expand(file, true)
        }
        return .match(match, file)
    }

    // MARK: Replacing

    /// What someone who looks at the list sees of each match.
    struct Shown: Equatable {
        let path: [UInt8]
        let line: String
        let start: ByteOffset
        let end: ByteOffset
        let replacement: String?
        let isChosen: Bool
    }

    var shown: [Shown] {
        files.flatMap { file in
            file.matches.map { match in
                let now = match.now
                return Shown(
                    path: Array(file.path.utf8), line: now.text, start: now.start - now.lineStart,
                    end: now.end - now.lineStart, replacement: now.replacement, isChosen: match.isChosen
                )
            }
        }
    }

    /// The match in the same place as one from an earlier search.
    func row(like old: Row) -> Row? {
        guard let match = old.match, let file = file(at: old.file.path), file.isExpanded else {
            return nil
        }
        return file.matches.first { $0.now.start == match.now.start }.map { .match($0, file) }
    }

    /// The changes that make the chosen replacements.
    var changes: [FileChanges] {
        files.compactMap { file in
            let changes = file.matches.filter(\.isChosen).compactMap { match in
                match.found.replacement.map {
                    Change(start: match.found.start, end: match.found.end, text: $0)
                }
            }
            return changes.isEmpty ? nil : FileChanges(to: file.source, changes)
        }
    }

    /// Takes the matches that were replaced out. The others are in the text that made.
    ///
    /// `isOpen` is for a file that hears of its own changes.
    func replaced(_ made: [FileChanges], as changed: ChangedTogether, isOpen: (String) -> Bool) {
        // The answer has them in the order they were asked for.
        for (change, text) in zip(made, changed.files) {
            guard let file = file(at: change.path) else {
                continue
            }
            let starts = Set(change.changes.map(\.start))
            file.matches.removeAll { starts.contains($0.found.start) }
            let map = OffsetMap(change.changes)
            for match in file.matches {
                match.found = match.found.moved(by: map)
            }
            if !isOpen(change.path) {
                file.follow(change.changes)
            }
            file.source = FoundText(
                path: file.path, documentID: text.documentID, version: text.version, matches: []
            )
        }
        files.removeAll { $0.matches.isEmpty }
        byPath = byPath.filter { !$0.value.matches.isEmpty }
        knownRows = nil
    }
}
#endif
