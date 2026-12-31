import AppKit
import Testing
@testable import Transom
import TransomKit

struct IncomingFilesTests {
    private static func runner() -> Runner {
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), retrying: .whenTold
        ) { throw ConnectionFailure.unreachable }
        return Runner(id: Runner.thisMacID, name: "This Mac", paired: nil, client: client)
    }

    private static func incoming(from app: UUID, _ runner: Runner) throws -> IncomingFiles? {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let item = NSPasteboardItem()
        var fromTree = IncomingFiles.FromTree(runnerID: runner.id, path: "/shop/notes", isFolder: true)
        fromTree.app = app
        item.setData(try JSONEncoder().encode(fromTree), forType: .transomTreeItem)
        item.setString(URL(filePath: "/other/notes").absoluteString, forType: .fileURL)
        pasteboard.writeObjects([item])
        return IncomingFiles(on: pasteboard, runners: [runner])
    }

    @Test func aTreesOwnFilesComeFromTheirRunner() throws {
        let runner = Self.runner()
        defer { runner.stop() }
        let files = try #require(try Self.incoming(from: IncomingFiles.FromTree.thisApp, runner))
        #expect(files.place == .runner(runner))
        #expect(files.paths == ["/shop/notes"])
    }

    @Test func anotherMacsClipboardIsntTakenForThisOnes() throws {
        let runner = Self.runner()
        defer { runner.stop() }
        let files = try #require(try Self.incoming(from: UUID(), runner))
        #expect(files.place == .thisMac)
        #expect(files.paths == ["/other/notes"])
    }
}
