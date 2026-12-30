import Foundation
import Synchronization
@testable import Transom
import TransomKit

/// A folder that stands in for another computer's disk, where things can be made to go wrong.
nonisolated final class ScriptedEnd: CopyEnd {
    let computer: String
    let hasTrash: Bool
    private let disk: MacFiles
    /// Called before each piece is read or written, with the file's path or its folder's, and how many there
    /// were before it.
    private let beforePiece: @Sendable (String, Int) throws -> Void
    /// Changes what a listing says.
    private let listing: @Sendable (FileDetails) -> FileDetails
    private let pieces = Atomic(0)

    init(
        _ computer: String, trash: URL, hasTrash: Bool = true,
        beforePiece: @escaping @Sendable (String, Int) throws -> Void = { _, _ in () },
        listing: @escaping @Sendable (FileDetails) -> FileDetails = \.self
    ) {
        self.computer = computer
        self.hasTrash = hasTrash
        self.listing = listing
        self.beforePiece = beforePiece
        disk = MacFiles { path in
            let trashed = trash.appending(path: UUID().uuidString).path(percentEncoded: false)
            try FileManager.default.moveItem(atPath: path, toPath: trashed)
            return trashed
        }
    }

    private func countPiece(_ path: String) throws {
        try beforePiece(path, pieces.add(1, ordering: .relaxed).oldValue)
    }

    func resolved(_ path: String) -> String {
        disk.resolved(path)
    }

    @concurrent
    func look(at path: String) async throws -> FileDetails {
        listing(try await disk.look(at: path))
    }

    @concurrent
    func read(_ path: String, from offset: Int, length: Int, revision: String) async throws -> Data {
        try countPiece(path)
        return try await disk.read(path, from: offset, length: length, revision: revision)
    }

    @concurrent
    func makeFolder(at path: String, _ placement: Placement) async throws {
        try await disk.makeFolder(at: path, placement)
    }

    @concurrent
    func makeLink(at path: String, to target: String, _ placement: Placement) async throws {
        try await disk.makeLink(at: path, to: target, placement)
    }

    @concurrent
    func write(_ data: Data, of copyID: String, in folder: String, at offset: Int) async throws {
        try countPiece(folder)
        try await disk.write(data, of: copyID, in: folder, at: offset)
    }

    @concurrent
    func put(_ copyID: String, at path: String, as details: FileDetails, _ placement: Placement) async throws {
        try await disk.put(copyID, at: path, as: details, placement)
    }

    @concurrent
    func duplicate(_ path: String, to destination: String, _: Placement) async throws {
        try FileManager.default.copyItem(atPath: path, toPath: destination)
    }

    @concurrent
    func finish() async {
        await disk.finish()
    }
}
