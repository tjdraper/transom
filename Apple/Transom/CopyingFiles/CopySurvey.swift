#if os(macOS)
import Foundation
import TransomKit

/// Something to copy: one of the things that were asked for, or something in one.
nonisolated struct CopyNode: Sendable {
    /// Its source doesn't tell it apart, since a folder and something in it can both be asked for.
    struct Place: Hashable {
        let top: Int
        let relative: String
    }

    /// Which of the things that were asked for it's in, or is.
    let top: Int
    /// Where it is in that, or empty for that itself.
    let relative: String
    let source: String
    let details: FileDetails

    var place: Place {
        Place(top: top, relative: relative)
    }

    /// The folder it's in, or nil for what was asked for.
    var parentPlace: Place? {
        guard !relative.isEmpty else {
            return nil
        }
        return Place(top: top, relative: relative.contains("/") ? relative.parentPath : "")
    }

    /// Its path for a person, which starts with the name of what was asked for.
    func shown(in requests: [CopyRequest]) -> String {
        relative.isEmpty ? requests[top].name : requests[top].name.appendingPathComponent(relative)
    }
}

/// Looks at everything that's to be copied, before any of it is.
nonisolated struct CopySurvey: Sendable {
    struct Found: Sendable {
        /// What was asked for, then what's directly in that, and so on.
        var levels: [[CopyNode]] = []
        var failures: [CopyFailure] = []
    }

    private typealias Level = (nodes: [CopyNode], failures: [CopyFailure])

    let source: any CopyEnd

    /// Only what was asked for, and not what's in it.
    func outermost(_ requests: [CopyRequest]) async -> Found {
        var found = Found()
        var level: [CopyNode] = []
        for (index, request) in requests.enumerated() where !Task.isCancelled {
            do {
                let details = try await source.look(at: request.source)
                if let error = Self.refusal(of: request.name, details) {
                    throw error
                }
                level.append(CopyNode(top: index, relative: "", source: request.source, details: details))
            } catch {
                found.failures.append(CopyFailure(path: request.name, error: error))
            }
        }
        found.levels = level.isEmpty ? [] : [level]
        return found
    }

    func everything(in requests: [CopyRequest]) async -> Found {
        var found = await outermost(requests)
        while let level = found.levels.last, !Task.isCancelled {
            let next = await contents(of: level.filter { $0.details.kind == "folder" }, requests)
            found.failures += next.failures
            if next.nodes.isEmpty {
                break
            }
            found.levels.append(next.nodes)
        }
        return found
    }

    private func contents(of folders: [CopyNode], _ requests: [CopyRequest]) async -> Level {
        var levels: [Level] = Array(repeating: ([], []), count: folders.count)
        await withTaskGroup(of: (Int, Level).self) { group in
            for (index, folder) in folders.enumerated() where !Task.isCancelled {
                if index >= FileCopier.atOnce, let (index, level) = await group.next() {
                    levels[index] = level
                }
                group.addTask { (index, await contents(of: folder, requests)) }
            }
            for await (index, level) in group {
                levels[index] = level
            }
        }
        return (levels.flatMap(\.nodes), levels.flatMap(\.failures))
    }

    private func contents(of folder: CopyNode, _ requests: [CopyRequest]) async -> Level {
        // A folder that was asked for came with what's in it.
        var entries = folder.details.entries
        let path = folder.shown(in: requests)
        if entries == nil {
            do {
                entries = try await source.look(at: folder.source).entries
            } catch {
                return ([], [CopyFailure(path: path, error: error)])
            }
        }
        var level: Level = ([], [])
        for entry in entries ?? [] {
            let name = entry.name ?? ""
            if let error = Self.refusal(of: name, entry) {
                level.failures.append(CopyFailure(path: path.appendingPathComponent(name), error: error))
                continue
            }
            level.nodes.append(CopyNode(
                top: folder.top,
                relative: folder.relative.isEmpty ? name : folder.relative.appendingPathComponent(name),
                source: folder.source.appendingPathComponent(name), details: entry
            ))
        }
        return level
    }

    /// A name comes from another computer, and has to stay a name in the folder it's for, whatever it is.
    private static func refusal(of name: String, _ details: FileDetails) -> RunnerError? {
        if let error = details.error {
            return error
        }
        if !FileName.isUsable(name) || details.unusable == true {
            return RunnerError(code: .unreadable, message: String(localized: "Its name can’t be used."))
        }
        if !["file", "folder", "link"].contains(details.kind) {
            return RunnerError(code: .unreadable, message: String(localized: "It isn’t a file, a folder, or a link."))
        }
        return nil
    }
}
#endif
