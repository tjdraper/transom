import Foundation

/// Copying files goes over a connection of its own, so a large one never holds up what's typed or opened.
extension RunnerClient {
    /// The most bytes of a file one message holds, as §8 of the spec says.
    public static let largestPiece = 1 << 20

    /// Connects to the same runner once more. Whoever asks for it has to `stop()` it, which is also how
    /// copying is given up, and once it's lost it stays that way.
    public nonisolated func connectForCopying() async throws -> RunnerClient {
        let copying = RunnerClient(
            client: client, interactive: false, identity: identity,
            // It opens no documents, so there's never anything to keep here.
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "transom-\(UUID().uuidString)"),
            retrying: .whenTold, connect: connect
        )
        await copying.start()
        for await event in copying.events {
            switch event {
            case .state(.connected): return copying
            case .state(.offline), .state(.refused):
                await copying.stop()
                throw NotConnected()
            default: break
            }
        }
        await copying.stop()
        throw NotConnected()
    }

    /// Reads part of a file as it was at a revision, and is refused with `outOfDate` when it has changed.
    public nonisolated func readFile(
        _ path: String, from offset: Int, length: Int, revision: String
    ) async throws -> Data {
        try await readPiece(of: path, from: offset, length: length, revision: revision).data
    }

    /// The same, of whatever the file is now when no revision is given.
    public nonisolated func readPiece(
        of path: String, from offset: Int, length: Int, revision: String? = nil
    ) async throws -> FilePiece {
        var asked: [String: JSONValue] = [
            "path": .string(path), "offset": .integer(Int64(offset)), "length": .integer(Int64(length)),
        ]
        asked["revision"] = revision.map { .string($0) }
        let answer: JSONValue = try await request("files/read", JSONValue.object(asked))
        guard case let .object(members) = answer, case let .string(text) = members["data"],
              case let .integer(size) = members["size"], case let .string(revision) = members["revision"],
              let data = Data(base64Encoded: text) else {
            throw MalformedMessage()
        }
        return FilePiece(data: data, size: Int(size), revision: revision)
    }

    /// Sends the next piece of a file. One at 0 starts it over.
    public nonisolated func sendFile(
        _ data: Data, as uploadID: String, to folder: String, at offset: Int
    ) async throws {
        let _: Nothing = try await request("files/send", JSONValue.object([
            "uploadId": .string(uploadID), "folder": .string(folder), "offset": .integer(Int64(offset)),
            "data": .string(data.base64EncodedString()),
        ]))
    }
}
