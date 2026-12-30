#if os(macOS)
import Foundation
import TransomKit

/// Where files are copied from or to: this Mac's own disk, or a runner's. Both refuse things with a runner's
/// error codes, so one set of rules covers every direction.
nonisolated protocol CopyEnd: Sendable {
    /// The ID of the runner on the same computer.
    var computer: String { get }
    var hasTrash: Bool { get }

    /// A path without links on the way, where this Mac can tell.
    func resolved(_ path: String) -> String

    /// What's at a path, and in it when it's a folder. No link is followed.
    @concurrent
    func look(at path: String) async throws -> FileDetails

    /// Part of a file as it was at a revision. It's `outOfDate` when the file has changed since.
    @concurrent
    func read(_ path: String, from offset: Int, length: Int, revision: String) async throws -> Data

    @concurrent
    func makeFolder(at path: String, _ placement: Placement) async throws

    @concurrent
    func makeLink(at path: String, to target: String, _ placement: Placement) async throws

    /// Writes the next piece of a file, where nobody takes it for one yet. A piece at 0 starts it over.
    @concurrent
    func write(_ data: Data, of copyID: String, in folder: String, at offset: Int) async throws

    /// Puts a file in place whose pieces are all written.
    @concurrent
    func put(_ copyID: String, at path: String, as details: FileDetails, _ placement: Placement) async throws

    /// Copies something to another place on the same disk.
    @concurrent
    func duplicate(_ path: String, to destination: String, _ placement: Placement) async throws

    /// Lets go of what was written and not put in place.
    @concurrent
    func finish() async
}

/// Lets only so many go on at once, and has the others wait in line.
actor Turns {
    private var left: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ count: Int) {
        left = count
    }

    func take<Result: Sendable>(_ work: @concurrent @Sendable () async throws -> Result) async rethrows -> Result {
        if left > 0 {
            left -= 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
        defer {
            if waiting.isEmpty {
                left += 1
            } else {
                waiting.removeFirst().resume()
            }
        }
        return try await work()
    }
}
#endif
