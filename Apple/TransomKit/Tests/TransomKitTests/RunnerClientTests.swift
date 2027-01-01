import Foundation
import Testing
@testable import TransomKit

/// Stands in for the editor: the text on screen, and what's typed in it.
private final class Screen {
    let link: DocumentLink
    var text = ""
    private(set) var isReady = false
    private var composed: [Change] = []

    init(_ link: DocumentLink) {
        self.link = link
    }

    func take(_ arrivals: [TextArrival]) throws {
        for arrival in arrivals {
            switch arrival {
            case let .start(start): text = start.string
            case let .more(more, _): text = more.string
            case .finish: isReady = true
            case let .changes(changes): text = try Change.apply(changes, to: text)
            case let .replacement(whole): text = whole.string
            }
        }
    }

    func update() throws {
        try take(link.takeArrivals())
    }

    /// Types in the middle, where nothing else changes, and holds on to it when composing.
    func type(_ typed: String, isComposing: Bool = false) throws {
        try take(link.startTyping())
        let mark = text.utf8.firstIndex(of: UInt8(ascii: "#")) ?? text.utf8.endIndex
        let middle = ByteOffset(text.utf8.distance(from: text.utf8.startIndex, to: mark))
        let change = Change(start: middle, end: middle, text: typed)
        text = try Change.apply([change], to: text)
        composed = Change.compose(composed, [change])
        if !isComposing {
            finish()
        }
    }

    func finish() {
        let changes = composed
        composed = []
        link.finishTyping(changes)
    }
}

struct RunnerClientTests {
    private static let info = ClientInfo(kind: "app", version: "1", platform: "macOS")

    private let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")

    private func client(of runner: FakeRunner, smallText: ByteOffset = 1000) async -> RunnerClient {
        let client = RunnerClient(
            client: Self.info, identity: nil, keptEdits: folder, retrying: .whenTold, smallText: smallText
        ) {
            runner.connect()
        }
        await client.start()
        return client
    }

    private func waitUntil(_ what: String, _ isTrue: () async throws -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while try await !isTrue() {
            try #require(ContinuousClock.now < deadline, "waited too long: \(what)")
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private func openScreen(_ client: RunnerClient) async throws -> Screen {
        let screen = Screen(await client.open("/a"))
        try await waitUntil("it opens") {
            try screen.update()
            return screen.isReady
        }
        return screen
    }

    /// One client after another, as when the app is quit and opened again, and everything typed in them.
    private struct Person {
        var client: RunnerClient
        var screen: Screen
        /// How large a text this computer keeps with its first edit.
        let smallText: ByteOffset
        var typed = ""
        var isComposing = false
    }

    private func relaunch(_ person: inout Person, with runner: FakeRunner) async throws {
        let screen = person.screen
        screen.finish()
        person.isComposing = false
        // Until the client has it, it's in memory only, as it is for a moment in the app.
        try await waitUntil("the client takes what's typed") { !screen.link.isAhead }
        await person.client.stop()
        person.client = await client(of: runner, smallText: person.smallText)
        person.screen = try await openScreen(person.client)
        #expect(person.screen.text.contains(person.typed + "#"), "the edits kept on disk came back")
    }

    @Test func copyingHasAConnectionOfItsOwn() async throws {
        // Arrange
        let runner = FakeRunner(text: "")
        let client = await client(of: runner)
        try await waitUntil("it connects") {
            (try? await client.request("ping", Nothing(), as: Nothing.self)) != nil
        }

        // Act. The runner drops the last one it was reached on.
        let copying = try await client.connectForCopying()
        try await copying.sendFile(Data([0, 255]), as: "up_1", to: "/shop", at: 0)
        runner.drop()

        // Assert
        await #expect(throws: NotConnected.self) {
            for _ in 0 ..< 1000 {
                try await copying.sendFile(Data(), as: "up_1", to: "/shop", at: 2)
            }
        }
        let _: Nothing = try await client.request("ping", Nothing())
        #expect(runner.methods.contains("files/send"))
        await copying.stop()
        await client.stop()
    }

    // Every other one treats the text as a large one is, and gets it in pieces.
    @Test(arguments: 0 ..< 24)
    func nothingTypedIsLostWhateverHappens(seed: UInt64) async throws {
        // Arrange
        var random = SeededRandom(seed: seed)
        let isLarge = seed.isMultiple(of: 2)
        let runner = FakeRunner(text: "start\n#\nend\n", piece: isLarge ? 7 : .max)
        let first = await client(of: runner, smallText: isLarge ? 0 : 1000)
        var person = Person(client: first, screen: try await openScreen(first), smallText: isLarge ? 0 : 1000)

        // Act
        for step in 0 ..< 120 {
            switch Int.random(in: 0 ..< 12, using: &random) {
            case 0 ..< 5:
                person.isComposing = Bool.random(using: &random)
                try person.screen.type("\(step)é,", isComposing: person.isComposing)
                person.typed += "\(step)é,"
            case 5: try runner.addAtStart("s\(step)\n")
            case 6: try runner.addAtEnd("e\(step)日\n")
            case 7:
                runner.drop()
                await person.client.retry()
            case 8: try await relaunch(&person, with: runner)
            case 9: try await Task.sleep(for: .microseconds(200))
            case _ where !person.isComposing: try person.screen.update()
            default: break
            }
        }
        person.screen.finish()

        // Assert
        let (client, screen) = (person.client, person.screen)
        try await waitUntil("both have the same text") {
            await client.retry()
            try screen.update()
            return !screen.link.isAhead && Array(screen.text.utf8) == Array(runner.text.utf8)
        }
        #expect(runner.text.contains(person.typed + "#"), "everything typed, once each, and in order")
        try await waitUntil("nothing is kept once it's answered") {
            await client.retry()
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
            return names.allSatisfy { !$0.hasSuffix(".edits") }
        }
        await client.stop()
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func whatsTypedWhileDisconnectedIsSentLater() async throws {
        // Arrange
        let runner = FakeRunner(text: "#")
        let client = await client(of: runner)
        let screen = try await openScreen(client)
        runner.drop()
        try await waitUntil("it's offline") {
            do {
                let _: Nothing = try await client.request("ping", Nothing())
                return false
            } catch is NotConnected {
                return true
            }
        }

        // Act
        try screen.type("typed")
        await client.pump()

        // Assert
        #expect(runner.text == "#")
        #expect(screen.link.status.isWaiting)
        await client.retry()
        try await waitUntil("it's sent") { runner.text == "typed#" }
        await client.stop()
    }

    @Test func aRequestIsAnsweredRefusedOrLost() async throws {
        // Arrange
        let runner = FakeRunner(text: "")
        let client = await client(of: runner)
        try await waitUntil("it connects") {
            (try? await client.request("echo", Nothing(), as: Nothing.self)) != nil
        }

        // Act and assert
        let echoed: PathReference = try await client.request("echo", PathReference(path: "/é"))
        #expect(echoed.path == "/é")
        await #expect(throws: RunnerError.self) {
            let _: Nothing = try await client.request("refused", Nothing())
        }
        let lost = Task { () -> Nothing in try await client.request("never/answered", Nothing()) }
        try await waitUntil("it's sent") { runner.methods.contains("never/answered") }
        runner.drop()
        await #expect(throws: NotConnected.self) { try await lost.value }
        await client.stop()
    }

    @Test func aRefusedSaveSaysWhy() async throws {
        // Arrange
        let runner = FakeRunner(text: "#")
        runner.refuseToSave()
        let client = await client(of: runner)
        let screen = try await openScreen(client)

        // Act
        try screen.type("x")
        await client.save([DocumentToSave(screen.link)])

        // Assert
        try await waitUntil("it says why") { screen.link.status.saveRefusal?.code == .writeFailed }
        #expect(runner.text == "x#")
        #expect(runner.saves == 1)
        await client.stop()
    }

    @Test func aFileIsSavedAsAnotherOnceItsEditsAreAnswered() async throws {
        // Arrange
        let runner = FakeRunner(text: "one#")
        let client = await client(of: runner)
        let screen = try await openScreen(client)
        try screen.type("!")

        // Act
        let save = DocumentToSave(screen.link, encoding: "latin-1")
        try await client.save(save, as: "/b")

        // Assert
        #expect(runner.text == "one!#")
        #expect(runner.methods.suffix(3) == ["document/edit", "document/setEncoding", "document/saveAs"])
        runner.refuseSavingAs()
        await #expect(throws: RunnerError.self) { try await client.save(save, as: "/b", replacing: "r_1") }
        #expect(runner.methods.filter { $0 == "document/saveAs" }.count == 2, "the file to replace has changed")
        await client.stop()
        await #expect(throws: NotConnected.self) { try await client.save(save, as: "/b") }
    }

    @Test func aFileIsGivenItsEncodingBeforeItsSaved() async throws {
        // Arrange
        let runner = FakeRunner(text: "#")
        let client = await client(of: runner)
        let screen = try await openScreen(client)

        // Act
        try screen.type("x")
        await client.save([DocumentToSave(screen.link, encoding: "latin-1")])
        try await waitUntil("it's saved") { runner.saves == 1 }
        await client.save([DocumentToSave(screen.link, encoding: "latin-1")])
        try await waitUntil("it's saved again") { runner.saves == 2 }

        // Assert. It already has the encoding the second time.
        let sent = runner.methods.filter { ["document/edit", "document/setEncoding", "documents/save"].contains($0) }
        #expect(sent == ["document/edit", "document/setEncoding", "documents/save", "documents/save"])
        await client.stop()
    }

    @Test func aFileTypedInAMomentAgoIsUnsavedToo() async throws {
        // Arrange
        let client = await client(of: FakeRunner(text: "#"))
        let screen = try await openScreen(client)

        // Act
        try screen.type("x")
        let unsaved = try await client.unsavedPaths()

        // Assert. The runner knows of the other.
        #expect(unsaved == ["/a", "/b"])
        await client.stop()
    }

    @Test func aRecordThatCantBeReadIsLeftAlone() async throws {
        // Arrange
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: folder.appending(path: "damaged.edits"))
        try Data("mine".utf8).write(to: folder.appending(path: "mine.text"))
        let runner = FakeRunner(text: "#")

        // Act
        let client = await client(of: runner)

        // Assert
        for await event in client.events {
            if case .keepingEdits(false) = event {
                break
            }
        }
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "damaged.edits").path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "mine.text").path))
        await client.stop()
        try FileManager.default.removeItem(at: folder)
    }

    @Test func aNewCommitIsPassedOn() async throws {
        // Arrange. The notification is the one every client's tests share.
        let shared = try SharedFixtures.exchange("20-the-last-commits-text").steps.compactMap(\.runner)
        let messages = try shared.map { try Envelope(body: JSONEncoder().encode($0)) }
        let changed = try #require(messages.first { $0.method == "git/changed" })
        let runner = FakeRunner(text: "#")
        let client = await client(of: runner)
        _ = try await openScreen(client)

        // Act
        try runner.tell("git/changed", changed.params ?? .null)

        // Assert
        for await event in client.events {
            if case let .lastCommitChanged(projectID) = event {
                #expect(projectID == "p_1")
                break
            }
        }
        await client.stop()
    }

    @Test func marksInTheFileTreeArePassedOn() async throws {
        // Arrange
        let marks = try SharedFixtures.exchange("35-marks-in-the-file-tree").steps.compactMap(\.runner)
            .map { try Envelope(body: JSONEncoder().encode($0)) }.filter { $0.method == "git/marked" }
        let runner = FakeRunner(text: "#")
        let client = await client(of: runner)
        _ = try await openScreen(client)

        // Act
        try runner.tell("git/marked", try #require(marks.first?.params))

        // Assert
        for await event in client.events {
            if case let .marked(folders) = event {
                #expect(folders.first == MarkedFolder(path: "/home/sam/shop", changed: ["src"], new: ["notes.txt"]))
                #expect(folders.count == 2)
                break
            }
        }
        await client.stop()
    }

    @Test func theLastCommitsTextIsRead() throws {
        // Arrange
        let answers = try SharedFixtures.exchange("20-the-last-commits-text").steps.compactMap(\.runner)
            .map { try Envelope(body: JSONEncoder().encode($0)) }

        // Act
        let texts = answers.compactMap { try? $0.result?.decode(as: CommittedText.self) }

        // Assert
        #expect(texts.first?.text == "one\ntwo\nthree\n" && texts.last?.text == "one\n")
        #expect(texts.dropFirst().dropLast().allSatisfy { $0.text == nil && $0.state != "committed" })
    }

    @Test func itWaitsLongerEachTime() {
        let policy = RetryPolicy.doubling(from: .seconds(1), upTo: .seconds(300))
        let delays = (1 ... 10).map { policy.delay(afterFailures: $0) }
        #expect(delays == [1, 2, 4, 8, 16, 32, 64, 128, 256, 300].map(Duration.seconds))
        #expect(RetryPolicy.whenTold.delay(afterFailures: 1) == nil)
    }
}

private struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
