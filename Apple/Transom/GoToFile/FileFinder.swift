#if os(macOS)
import CxxStdlib
import Foundation
import Observation
import os
import TransomCore
import TransomKit

/// A file as Go to File lists it.
struct ListedFile: Identifiable {
    let path: String
    let name: TypedText
    /// The folder it's in, from the project's own.
    let folder: TypedText

    var id: String {
        path
    }

    /// `typed` counts bytes of the whole path.
    init(_ path: String, inProjectAt root: String, typed: [Range<Int>] = []) {
        self.path = path
        let name = path.lastPathComponent
        let relative = path.relative(to: root)
        let nameStart = path.utf8.count - name.utf8.count
        let folderStart = path.utf8.count - relative.utf8.count
        self.name = TypedText(name, typed: Self.part(of: typed, from: nameStart, to: path.utf8.count))
        // Without the slash before the name.
        let folder = String(relative.dropLast(name.count + (relative == name ? 0 : 1)))
        self.folder = TypedText(
            folder, typed: Self.part(of: typed, from: folderStart, to: folderStart + folder.utf8.count)
        )
    }

    private static func part(of typed: [Range<Int>], from start: Int, to end: Int) -> [Range<Int>] {
        typed.map { $0.clamped(to: start ..< end) }.filter { !$0.isEmpty }
            .map { $0.lowerBound - start ..< $0.upperBound - start }
    }
}

/// Finds a project's files as their names are typed. Each letter ends the search for what was typed before it.
@Observable
final class FileFinder {
    enum Kind {
        /// Any file in the project.
        case any
        /// Only those opened lately.
        case recent
    }

    private static let logger = Logger(subsystem: "transom.app", category: "search")
    private static let most = 100

    let kind: Kind
    var typed = "" {
        didSet {
            if typed != oldValue {
                find()
            }
        }
    }

    var includesIgnored = false {
        didSet { find() }
    }

    /// Those found last, which stay until there's an answer for what's typed now.
    private(set) var files: [ListedFile] = []
    private(set) var failure: String?
    private(set) var isFinding = false

    @ObservationIgnored private let project: OpenProject
    /// The file to go to a line in when only a line is typed.
    @ObservationIgnored private let front: String?
    @ObservationIgnored private let open: (String, EditorPosition.Place?) -> Void
    @ObservationIgnored private var finding: Task<Void, Never>?
    @ObservationIgnored private var recent: [String]
    /// Whether Return was pressed before the answer was here.
    @ObservationIgnored private var isChoosingFirst = false

    init(
        _ kind: Kind, in project: OpenProject, over front: String?,
        open: @escaping (String, EditorPosition.Place?) -> Void
    ) {
        self.kind = kind
        self.project = project
        self.front = front
        self.open = open
        // Whoever asks for another file isn't after the one they're looking at.
        recent = project.recentFiles.paths.filter { $0 != front }
        find()
    }

    private var root: String {
        project.project.path
    }

    var query: FileQuery {
        FileQuery(typed, inProjectAt: root)
    }

    /// Opens a file, or the first one found once it's known.
    func choose(_ file: ListedFile?) {
        if isFinding, file == nil || file?.id == files.first?.id {
            isChoosingFirst = true
        } else if let file {
            open(file.path, query.place)
        }
    }

    func stop() {
        finding?.cancel()
    }

    private func find() {
        finding?.cancel()
        isChoosingFirst = false
        let query = query
        if query.name.isEmpty, query.place != nil, let front {
            show([ListedFile(front, inProjectAt: root)])
            return
        }
        guard query.name.isEmpty || kind == .any else {
            show(recentFiles(named: query.name))
            return
        }
        if query.name.isEmpty {
            show(recentFiles(named: ""))
        }
        isFinding = true
        let search = FileSearch(
            projectID: project.project.id, query: query.name, limit: Self.most, includeIgnored: includesIgnored
        )
        let started = ContinuousClock.now
        finding = Task { [client = project.runner.client] in
            do {
                let result: FileSearchResult = try await client.request("search/files", search)
                if !Task.isCancelled {
                    let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
                    Self.logger.info("""
                    found \(result.files.count, privacy: .public) files by name in \(milliseconds, privacy: .public) ms
                    """)
                    take(result.files, for: query)
                }
            } catch {
                if !Task.isCancelled {
                    isFinding = false
                    failure = files.isEmpty ? FailureText.text(for: error, on: project.runner) : nil
                }
            }
        }
    }

    private func take(_ found: [FoundPath], for query: FileQuery) {
        if query.name.isEmpty {
            recent += found.map(\.path).filter { $0 != front && !recent.contains($0) }
            show(recentFiles(named: ""))
        } else {
            show(found.map { file in
                ListedFile(file.path, inProjectAt: root, typed: file.matched.map { $0.start.bytes ..< $0.end.bytes })
            })
        }
    }

    private func show(_ files: [ListedFile]) {
        isFinding = false
        failure = nil
        self.files = files
        if isChoosingFirst {
            isChoosingFirst = false
            choose(files.first)
        }
    }

    private func recentFiles(named name: String) -> [ListedFile] {
        guard !name.isEmpty else {
            return recent.map { ListedFile($0, inProjectAt: root) }
        }
        let query = transom.NameQuery(std.string(name))
        // As the runner has it for any file: letters all in the name count for more.
        let forName: Int64 = 20
        // Sorting keeps the order of what's as good.
        return recent.compactMap { path -> (file: ListedFile, score: Int64)? in
            let relative = path.relative(to: root)
            let match = query.match(std.string(relative))
            guard match.isMatch() else {
                return nil
            }
            let start = path.utf8.count - relative.utf8.count
            let typed = (0 ..< match.partCount()).map { index in
                let part = match.part(index)
                return start + Int(part.start.value) ..< start + Int(part.end.value)
            }
            let isInName = query.match(std.string(path.lastPathComponent)).isMatch()
            return (ListedFile(path, inProjectAt: root, typed: typed), match.score() + (isInName ? forName : 0))
        }.sorted { $0.score > $1.score }.map(\.file)
    }
}
#endif
