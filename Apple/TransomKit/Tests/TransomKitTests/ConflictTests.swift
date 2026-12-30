import Foundation
import Testing
@testable import TransomKit

struct ConflictTests {
    private static let file = Source(kind: "file")
    private static let laptop = Source(kind: "device", name: "Laptop")

    private let runner = FakeRunner(text: "one\ntwo\nthree\n")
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

    private static func conflict(
        _ id: String, _ start: ByteOffset, _ end: ByteOffset, _ other: SentText = .text(""), from: Source = file
    ) -> Conflict {
        Conflict(conflictID: id, start: start, end: end, other: other, from: from)
    }

    private func opened(with conflicts: [Conflict]) async throws -> DocumentLink {
        let link = await client.open("/a")
        try await waitUntil("it connects") {
            (try? await client.conflicts(of: link)) != nil
        }
        try runner.add(conflicts)
        try await waitUntil("the conflicts come") { link.status.state.conflicts.count == conflicts.count }
        return link
    }

    private func waitUntil(_ what: String, _ isTrue: () async throws -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while try await !isTrue() {
            try #require(ContinuousClock.now < deadline, "waited too long: \(what)")
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    // MARK: Which come next

    @Test func theFilesComeFirstAndTheRestAfterThem() throws {
        let all = [
            Self.conflict("x_1", 0, 4, from: Self.laptop), Self.conflict("x_2", 0, 8), Self.conflict("x_3", 8, 8),
        ]
        #expect(try #require(ConflictsToSettle(in: all)).ids == ["x_2", "x_3"])
        #expect(try #require(ConflictsToSettle(in: [all[0]])).from == Self.laptop)
        #expect(ConflictsToSettle(in: []) == nil)
    }

    @Test func twoOnTheSameLinesAreSettledOneAtATime() throws {
        let all = [
            Self.conflict("x_1", 0, 8, from: Self.laptop), Self.conflict("x_2", 4, 8, from: Self.laptop),
            Self.conflict("x_3", 8, 14, from: Self.laptop),
        ]
        #expect(try #require(ConflictsToSettle(in: all)).ids == ["x_1", "x_3"])
    }

    @Test func oneWhoseTextIsStillComingIsntComplete() throws {
        #expect(try #require(ConflictsToSettle(in: [Self.conflict("x_1", 0, 4, .null)])).isComplete == false)
    }

    // MARK: Settling

    @Test func keepingMineChangesNoText() async throws {
        let link = try await opened(with: [Self.conflict("x_1", 4, 8, .text("2\n"))])
        try await client.settle(["x_1"], in: link)
        #expect(runner.text == "one\ntwo\nthree\n")
        #expect(link.status.state.conflicts.isEmpty)
        await client.stop()
    }

    @Test func usingTheOtherTakesItsLinesOnScreenToo() async throws {
        // Arrange
        let link = try await opened(with: [
            Self.conflict("x_1", 0, 4, .text("1\n")), Self.conflict("x_2", 8, 14, .text("3\n4\n")),
            Self.conflict("x_3", 4, 8, .text("zwei\n"), from: Self.laptop),
        ])
        _ = link.takeArrivals()

        // Act
        try await client.useOther(["x_1", "x_2"], in: link)

        // Assert
        #expect(runner.text == "1\ntwo\n3\n4\n")
        #expect(link.status.state.conflicts.map(\.conflictID) == ["x_3"])
        #expect(link.takeArrivals() == [.changes([
            Change(start: 0, end: 4, text: "1\n"), Change(start: 8, end: 14, text: "3\n4\n"),
        ])])
        await client.stop()
    }

    @Test func aChoiceMadeInAnotherTextIsRefused() async throws {
        // Arrange
        let link = try await opened(with: [Self.conflict("x_1", 4, 8, .text("2\n"))])
        let seen = try await client.conflicts(of: link).text
        _ = link.startTyping()
        link.finishTyping([Change(start: 0, end: 0, text: "typed ")])

        // Act and assert
        let refusal = await #expect(throws: RunnerError.self) {
            try await client.settle(
                ["x_1"], in: link, with: [Change(start: 4, end: 8, text: "2\n")], madeTo: seen
            )
        }
        #expect(refusal?.code == .outOfDate)
        #expect(runner.text == "typed one\ntwo\nthree\n")
        #expect(link.status.state.conflicts.count == 1)
        await client.stop()
    }

    @Test func aRefusalLeavesTheConflictAndTheDocumentAsTheyWere() async throws {
        // Arrange
        let link = try await opened(with: [Self.conflict("x_1", 4, 8, .text("2\n"))])
        runner.refuseToSettle()

        // Act and assert
        await #expect(throws: RunnerError.self) { try await client.useOther(["x_1"], in: link) }
        #expect(runner.text == "one\ntwo\nthree\n")
        #expect(link.status.state.conflicts.count == 1)
        #expect(link.status.refusal == nil)
        await client.stop()
    }

    @Test func oneThatsGoneIsRefused() async throws {
        let link = try await opened(with: [])
        let refusal = await #expect(throws: RunnerError.self) { try await client.useOther(["x_1"], in: link) }
        #expect(refusal?.code == .outOfDate)
        await client.stop()
    }
}
