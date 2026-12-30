#if os(macOS)
import Foundation
import TransomKit

/// A runner's files, over a connection that's only for copying.
nonisolated struct RunnerFiles: CopyEnd {
    // A runner closes a connection that has too much waiting for it.
    private static let piecesAtOnce = 8

    let computer: String
    let hasTrash: Bool
    let client: RunnerClient
    private let turns = Turns(piecesAtOnce)

    init(computer: String, hasTrash: Bool, client: RunnerClient) {
        self.computer = computer
        self.hasTrash = hasTrash
        self.client = client
    }

    func resolved(_ path: String) -> String {
        computer == Runner.thisMacID ? MacFiles.realPath(path) : path
    }

    @concurrent
    func look(at path: String) async throws -> FileDetails {
        try await client.request("files/look", PathReference(path: path))
    }

    @concurrent
    func read(_ path: String, from offset: Int, length: Int, revision: String) async throws -> Data {
        try await turns.take { try await client.readFile(path, from: offset, length: length, revision: revision) }
    }

    @concurrent
    func makeFolder(at path: String, _ placement: Placement) async throws {
        let _: Nothing = try await client.request(
            "files/create", FileCreation(path: path, isFolder: true, placement: placement)
        )
    }

    @concurrent
    func makeLink(at path: String, to target: String, _ placement: Placement) async throws {
        let _: Nothing = try await client.request(
            "files/create", FileCreation(path: path, linkTo: target, placement: placement)
        )
    }

    @concurrent
    func write(_ data: Data, of copyID: String, in folder: String, at offset: Int) async throws {
        try await turns.take { try await client.sendFile(data, as: copyID, to: folder, at: offset) }
    }

    @concurrent
    func put(_ copyID: String, at path: String, as details: FileDetails, _ placement: Placement) async throws {
        let _: Nothing = try await client.request("files/put", FilePut(
            uploadID: copyID, path: path, size: details.size ?? 0, modifiedAt: details.modifiedAt,
            isExecutable: details.executable == true, placement: placement
        ))
    }

    @concurrent
    func duplicate(_ path: String, to destination: String, _ placement: Placement) async throws {
        let _: Nothing = try await client.request(
            "files/duplicate", FileDuplication(from: path, to: destination, placement: placement)
        )
    }

    /// The runner deletes what's half-sent once the connection is closed.
    @concurrent
    func finish() async {
        await client.stop()
    }
}
#endif
