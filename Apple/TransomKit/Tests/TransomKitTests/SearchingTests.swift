import Foundation
import Testing
@testable import TransomKit

struct SearchingTests {
    /// The messages of an exchange with a method, or the answers to it, as the fixture has them.
    private func messages(_ exchange: String, _ method: String) throws -> (sent: [JSONValue], answers: [JSONValue]) {
        let steps = try SharedFixtures.exchange(exchange).steps
        let asked = steps.compactMap(\.client).filter { $0.members["method"] == .string(method) }
        let ids = asked.compactMap { $0.members["id"] }
        let answers = steps.compactMap(\.runner).filter { answer in
            answer.members["id"].map(ids.contains) == true && answer.members["result"] != nil
        }
        return (asked.compactMap { $0.members["params"] }, answers.compactMap { $0.members["result"] })
    }

    @Test func searchesAreAskedForAsTheSpecHasThem() throws {
        // Arrange
        let files = try messages("19-searching", "search/files")
        let texts = try messages("19-searching", "search/text")

        // Act and assert. What's read and written again is the same.
        for sent in files.sent {
            #expect(try JSONValue(encoding: sent.decode(as: FileSearch.self)) == sent)
        }
        for sent in texts.sent {
            #expect(try JSONValue(encoding: sent.decode(as: TextSearch.self)) == sent)
        }
        #expect(try files.answers.first?.decode(as: FileSearchResult.self).files == [
            FoundPath(path: "/home/sam/shop/src/Cart.php", matched: [.init(start: 19, end: 23)]),
        ])
        #expect(try texts.answers.first?.decode(as: TextSearchResult.self)
            == TextSearchResult(files: 2, matches: 2, limited: false))
    }

    @Test func manyFilesAreChangedAsTheSpecHasIt() throws {
        // Arrange
        let changes = try messages("18-many-files-at-once", "documents/changeTogether")
        let undoing = try messages("18-many-files-at-once", "documents/undoTogether")
        let names = ExchangeNames()

        // Act and assert
        for sent in changes.sent.map(names.fill) {
            #expect(try JSONValue(encoding: sent.decode(as: ChangeTogether.self)) == sent)
        }
        for sent in undoing.sent.map(names.fill) {
            #expect(try JSONValue(encoding: sent.decode(as: ChangeGroup.self)) == sent)
        }
        let paths = try changes.answers.first?.decode(as: ChangedTogether.self).files.map(\.path)
        #expect(paths == ["/home/sam/shop/a.php", "/home/sam/shop/b.php"])
        let refusals = try SharedFixtures.exchange("18-many-files-at-once").steps
            .compactMap { $0.runner?.members["error"] }.map { try $0.decode(as: RunnerError.self) }
        #expect(refusals.first?.outdatedPaths == ["/home/sam/shop/b.php"])
    }

    // MARK: Through the client

    private func connected(to runner: FakeRunner) async throws -> RunnerClient {
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)"),
            retrying: .whenTold
        ) { runner.connect() }
        await client.start()
        while (try? await client.request("ping", Nothing(), as: Nothing.self)) == nil {
            try await Task.sleep(for: .milliseconds(1))
        }
        return client
    }

    @Test func whatIsFoundArrivesBeforeTheResult() async throws {
        // Arrange
        let runner = FakeRunner(text: "")
        let client = try await connected(to: runner)

        // Act
        var steps: [TextSearchStep] = []
        for try await step in client.search(TextSearch(projectID: "p_1", query: "total")) {
            steps.append(step)
        }

        // Assert
        let match = TextMatch(start: 0, end: 5, line: 0, lineStart: 0, text: "total")
        #expect(steps == [
            .found([FoundText(path: "/a", revision: "r_1", matches: [match])]),
            .finished(TextSearchResult(files: 1, matches: 1, limited: false)),
        ])
        await client.stop()
    }

    @Test func aSearchNobodyWantsIsCancelled() async throws {
        // Arrange
        let runner = FakeRunner(text: "")
        let client = try await connected(to: runner)
        let searching = Task {
            for try await _ in client.search(TextSearch(projectID: "p_1", query: "never")) {
                Issue.record("it found something")
            }
        }
        while !runner.methods.contains("search/text") {
            try await Task.sleep(for: .milliseconds(1))
        }

        // Act
        searching.cancel()

        // Assert
        let deadline = ContinuousClock.now + .seconds(10)
        while !runner.methods.contains("cancel") {
            try #require(ContinuousClock.now < deadline, "nothing was cancelled")
            try await Task.sleep(for: .milliseconds(1))
        }
        await client.stop()
    }

    @Test func aSearchEndsWithTheConnection() async throws {
        // Arrange
        let runner = FakeRunner(text: "")
        let client = try await connected(to: runner)
        let searching = Task {
            for try await _ in client.search(TextSearch(projectID: "p_1", query: "never")) {
                Issue.record("it found something")
            }
        }
        while !runner.methods.contains("search/text") {
            try await Task.sleep(for: .milliseconds(1))
        }

        // Act
        runner.drop()

        // Assert
        await #expect(throws: NotConnected.self) { try await searching.value }
        await client.stop()
    }
}
