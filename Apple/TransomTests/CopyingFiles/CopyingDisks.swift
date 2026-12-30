import Foundation
import Synchronization
import Testing
@testable import Transom
import TransomKit

/// Two folders on this Mac's disk that stand in for two computers, and a third for their trash.
nonisolated struct Disks {
    let base = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    var here: URL { base.appending(path: "here") }
    var there: URL { base.appending(path: "there") }
    var trash: URL { base.appending(path: "trash") }

    init() throws {
        for folder in [here, there, trash] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url)
    }

    func requests(_ names: [String]) -> [CopyRequest] {
        names.map { CopyRequest(source: here.appending(path: $0).plainPath, folder: there.plainPath, name: $0) }
    }

    /// Everything in a folder, with every byte, mode, time, and link.
    static func contents(of folder: URL) throws -> [String: String] {
        let manager = FileManager.default
        var found: [String: String] = [:]
        for name in try manager.subpathsOfDirectory(atPath: folder.plainPath) {
            let path = folder.plainPath + "/" + name
            var info = stat()
            #expect(lstat(path, &info) == 0)
            switch info.st_mode & S_IFMT {
            case S_IFDIR: found[name] = "folder"
            case S_IFLNK: found[name] = "to " + (try manager.destinationOfSymbolicLink(atPath: path))
            default:
                let time = info.st_mtimespec
                let bytes = try Data(contentsOf: URL(filePath: path)).base64EncodedString()
                found[name] = "\(info.st_mode & 0o111 != 0) \(time.tv_sec).\(time.tv_nsec) \(bytes)"
            }
        }
        return found
    }

    func text(_ name: String) throws -> String {
        try String(contentsOf: there.appending(path: name), encoding: .utf8)
    }

    func namesThere() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: there.plainPath).sorted()
    }

    func remove() {
        try? FileManager.default.removeItem(at: base)
    }
}

nonisolated extension URL {
    var plainPath: String {
        let path = path(percentEncoded: false)
        return path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}

/// Answers each question with the next answer, and keeps what was asked.
nonisolated final class Answers: Sendable {
    private let left: Mutex<[CopyDecision]>
    private let questions = Mutex<[CopyConflict]>([])

    init(_ answers: [CopyDecision]) {
        left = Mutex(answers)
    }

    var asked: [CopyConflict] {
        questions.withLock(\.self)
    }

    func next(_ conflict: CopyConflict) -> CopyDecision {
        questions.withLock { $0.append(conflict) }
        return left.withLock { $0.isEmpty ? CopyDecision(answer: .skip, isForAll: false) : $0.removeFirst() }
    }
}

extension FileCopier {
    /// Copies, lets go of both ends, and checks that the progress got to its end.
    static func copy(
        _ requests: [CopyRequest], from source: ScriptedEnd, to destination: ScriptedEnd, pieceSize: Int = 4,
        _ answers: Answers = Answers([])
    ) async -> CopyOutcome {
        let progress = ProgressBox()
        let copier = FileCopier(
            from: source, to: destination, groupID: "g", pieceSize: pieceSize, ask: { answers.next($0) },
            report: { progress.set($0) }
        )
        let outcome = await copier.run(requests)
        await destination.finish()
        await source.finish()
        #expect(progress.isWhole || outcome.wasCancelled, "the progress ends where it should")
        return outcome
    }
}

nonisolated private final class ProgressBox: Sendable {
    private let last = Mutex(CopyProgress())

    var isWhole: Bool {
        last.withLock { $0.bytes == $0.bytesInAll && $0.files == $0.filesInAll }
    }

    func set(_ progress: CopyProgress) {
        last.withLock { $0 = progress }
    }
}
