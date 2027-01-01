import Foundation
import Testing
@testable import TransomKit

/// Finishing with a file that a command, such as Git, goes on with.
struct FinishingTests {
    private let runner = FakeRunner(text: "# Please write a message\n")
    private let client: RunnerClient

    init() async {
        client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)"),
            retrying: .whenTold
        ) { [runner] in
            runner.connect()
        }
        await client.start()
    }

    private func waitUntil(_ what: String, _ isTrue: () async throws -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while try await !isTrue() {
            try #require(ContinuousClock.now < deadline, "waited too long: \(what)")
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Opens the file, and types a line at its start.
    private func typed() async throws -> DocumentLink {
        let link = await client.open("/a")
        var hasText = false
        try await waitUntil("it opens") {
            hasText = hasText || link.takeArrivals().contains { if case .finish = $0 { true } else { false } }
            return hasText
        }
        _ = link.startTyping()
        link.finishTyping([Change(start: 0, end: 0, text: "Add a cart\n")])
        return link
    }

    @Test func savingReturnsOnceTheFileHasTheText() async throws {
        let link = try await typed()
        try await client.saveNow(DocumentToSave(link))
        #expect(runner.text == "Add a cart\n# Please write a message\n")
        #expect(runner.saves == 1)
        #expect(!link.status.state.unsaved)
        await client.stop()
    }

    @Test func savingIsTriedAgainWhenTheFileJustChanged() async throws {
        let link = try await typed()
        runner.changeBeforeSaving(times: 3)
        try await client.saveNow(DocumentToSave(link))
        #expect(runner.saves == 4)
        runner.changeBeforeSaving(times: 4)
        await #expect(throws: RunnerError.self) { try await client.saveNow(DocumentToSave(link)) }
        #expect(runner.saves == 8)
        await client.stop()
    }

    @Test func anAutomaticSaveLeavesADeletedFileAlone() async throws {
        // Arrange
        let link = try await typed()
        runner.deleteFile()

        // Act
        for _ in 1 ... 2 {
            let error = await #expect(throws: RunnerError.self) {
                try await client.saveNow(DocumentToSave(link, isAutomatic: true))
            }
            #expect(error?.code == .outOfDate)
        }

        // Assert
        #expect(runner.saves == 1, "it isn't tried again once that's known")
        #expect(link.status.state.file == "missing" && link.status.state.unsaved)
        try await client.saveNow(DocumentToSave(link))
        #expect(!link.status.state.unsaved, "a person can still save it")
        await client.stop()
    }

    @Test func aScratchFileIsClosedBeforeItIsDeleted() async throws {
        // Arrange
        let link = try await typed()

        // Act
        try await client.deleteScratch(link)

        // Assert
        #expect(runner.text == "Add a cart\n# Please write a message\n")
        #expect(runner.methods.suffix(2) == ["document/close", "documents/deleteScratch"])
        await client.stop()
    }

    @Test func aScratchFileThatIsGoneAlreadyIsDeleted() async throws {
        runner.refuse("documents/deleteScratch", with: .notFound)
        try await client.deleteScratch(try await typed())
        await client.stop()
    }

    @Test func aScratchFileOpenElsewhereIsNotDeleted() async throws {
        runner.refuse("documents/deleteScratch", with: .isOpen)
        let link = try await typed()
        await #expect(throws: RunnerError.self) { try await client.deleteScratch(link) }
        await client.stop()
    }

    @Test func aRefusedSaveSaysWhy() async throws {
        // Arrange
        let link = try await typed()
        runner.refuseToSave()

        // Act
        let error = await #expect(throws: RunnerError.self) { try await client.saveNow(DocumentToSave(link)) }

        // Assert
        #expect(error?.code == .writeFailed)
        #expect(link.status.state.unsaved)
        #expect(runner.text == "Add a cart\n# Please write a message\n")
        await client.stop()
    }

    @Test func aFileWithAConflictIsNotSaved() async throws {
        let link = try await typed()
        try await waitUntil("it's typed") { runner.methods.contains("document/edit") }
        try runner.add([Conflict(conflictID: "x_1", start: 0, end: 4, other: .text("Fix"), from: Source(kind: "file"))])
        try await waitUntil("the conflict comes") { !link.status.state.conflicts.isEmpty }
        await #expect(throws: RunnerError.self) { try await client.saveNow(DocumentToSave(link)) }
        #expect(runner.saves == 0)
        await client.stop()
    }

    @Test func revertingGoesBackToTheFilesText() async throws {
        let link = try await typed()
        try await client.revert(link)
        #expect(runner.text == "# Please write a message\n")
        #expect(!link.status.state.unsaved)
        await client.stop()
        await #expect(throws: NotConnected.self) { try await client.revert(link) }
    }

    @Test func aFileTheCommandWantsShownIsPassedOn() async throws {
        // Arrange
        try await waitUntil("it connects") { (try? await client.request("ping", Nothing(), as: Nothing.self)) != nil }

        // Act
        try runner.tell("open/requested", .object([
            "requestId": .string("o_1"), "path": .string("/日本.php"), "line": .integer(4), "untilClosed": .bool(true),
        ]))

        // Assert
        for await event in client.events {
            if case let .openRequested(request) = event {
                #expect(request.id == "o_1" && request.path == "/日本.php")
                #expect(request.line == 4 && request.column == nil && request.untilClosed == true)
                break
            }
        }
        await client.stop()
    }
}
