import Foundation
import Synchronization
import Testing
@testable import Transom
import TransomKit

struct FileCopierTests {
    @Test func aFolderArrivesWithEverythingInIt() async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        let folder = disks.here.appending(path: "shop")
        try disks.write("", to: folder.appending(path: "empty"))
        try disks.write("four", to: folder.appending(path: "a/four"))
        try disks.write("caf\u{e9} \u{1F600}\r\n\0", to: folder.appending(path: "a/b/caf\u{e9}.txt"))
        try disks.write("#!/bin/sh", to: folder.appending(path: ".hidden/run"))
        #expect(chmod(folder.appending(path: ".hidden/run").plainPath, 0o755) == 0)
        try FileManager.default.createDirectory(at: folder.appending(path: "none"), withIntermediateDirectories: false)
        for (name, target) in [("inside", "a/four"), ("outside", "../../nowhere"), ("around", ".")] {
            #expect(symlink(target, folder.appending(path: name).plainPath) == 0)
        }
        for number in 0 ..< 40 {
            let bytes = Data((0 ..< number * 3).map { _ in UInt8.random(in: 0 ... 255) })
            try bytes.write(to: folder.appending(path: "a/\(number)"))
        }
        let want = try Disks.contents(of: disks.here)

        // Act
        let outcome = await FileCopier.copy(
            disks.requests(["shop"]), from: ScriptedEnd("a", trash: disks.trash),
            to: ScriptedEnd("b", trash: disks.trash)
        )

        // Assert
        #expect(outcome.failures.isEmpty)
        #expect(outcome.placed == [disks.there.appending(path: "shop").plainPath])
        #expect(outcome.canBeUndone)
        #expect(try Disks.contents(of: disks.there) == want)
    }

    @Test func noNameLeadsOutOfTheFolder() async throws {
        // Arrange. The other computer says these are in the folder, and that a link is a folder too.
        let disks = try Disks()
        defer { disks.remove() }
        let source = disks.here.appending(path: "shop")
        try disks.write("fine", to: source.appending(path: "fine"))
        try disks.write("bad", to: source.appending(path: "sub/bad"))
        let hostile = ["../bad", "..", ".", "", "sub/bad", "/tmp/bad", "bad\0"]
        let victim = disks.base.plainPath
        let end = ScriptedEnd("a", trash: disks.trash, listing: { listed in
            guard listed.entries?.contains(where: { $0.name == "fine" }) == true else {
                return listed
            }
            let file = listed.entries?.first { $0.name == "fine" }
            let named = hostile.map {
                FileDetails(name: $0, kind: "file", revision: file?.revision, size: 4, modifiedAt: file?.modifiedAt)
            }
            let link = FileDetails(name: "sub", kind: "link", target: victim)
            return FileDetails(
                kind: "folder", revision: listed.revision, entries: named + [link] + (listed.entries ?? [])
            )
        })

        // Act
        let outcome = await FileCopier.copy(
            disks.requests(["shop"]), from: end, to: ScriptedEnd("b", trash: disks.trash)
        )

        // Assert
        #expect(outcome.failures.count == hostile.count + 1)
        #expect(try Disks.contents(of: disks.there).keys.sorted() == ["shop", "shop/fine", "shop/sub", "shop/sub/bad"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: victim).sorted() == ["here", "there", "trash"])
        #expect(!FileManager.default.fileExists(atPath: "/tmp/bad"))
        let askedFor = CopyRequest(source: source.plainPath, folder: disks.there.plainPath, name: "../out")
        let whole = await FileCopier.copy([askedFor], from: end, to: ScriptedEnd("b", trash: disks.trash))
        #expect(whole.placed.isEmpty && whole.failures.count == 1)
    }

    @Test func aFileThatChangesHalfwayIsNeverMixed() async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        let file = disks.here.appending(path: "log")
        try disks.write("one one one one", to: file)
        let end = ScriptedEnd("a", trash: disks.trash) { path, piece in
            if piece == 2 {
                try Data("two two two two two".utf8).write(to: URL(filePath: path))
            }
        }

        // Act
        let outcome = await FileCopier.copy(
            disks.requests(["log"]), from: end, to: ScriptedEnd("b", trash: disks.trash)
        )

        // Assert
        #expect(outcome.failures.isEmpty)
        #expect(try disks.text("log") == "two two two two two")
    }

    @Test func aFileThatNeverStopsChangingIsLeftOut() async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        try disks.write("one one one one", to: disks.here.appending(path: "log"))
        try disks.write("still", to: disks.here.appending(path: "still"))
        let end = ScriptedEnd("a", trash: disks.trash) { path, piece in
            if path.hasSuffix("log") {
                try Data("another \(piece)".utf8).write(to: URL(filePath: path))
            }
        }

        // Act
        let outcome = await FileCopier.copy(
            disks.requests(["log", "still"]), from: end, to: ScriptedEnd("b", trash: disks.trash)
        )

        // Assert
        #expect(outcome.failures.map(\.path) == ["log"])
        #expect((outcome.failures.first?.error as? RunnerError)?.code == .outOfDate)
        #expect(try disks.namesThere() == ["still"])
    }

    @Test(arguments: [(true, 0), (true, 7), (true, 23), (false, 0), (false, 5), (false, 30)])
    func aConnectionLostHalfwayLeavesOnlyWholeFiles(isReading: Bool, pieces: Int) async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        let names = (0 ..< 20).map { "file\($0)" }
        for name in names {
            try disks.write("all of \(name)", to: disks.here.appending(path: "shop/\(name)"))
        }
        let losing: @Sendable (String, Int) throws -> Void = { _, piece in
            if piece >= pieces {
                throw NotConnected()
            }
        }
        let calm: @Sendable (String, Int) throws -> Void = { _, _ in () }

        // Act
        let outcome = await FileCopier.copy(
            disks.requests(["shop"]),
            from: ScriptedEnd("a", trash: disks.trash, beforePiece: isReading ? losing : calm),
            to: ScriptedEnd("b", trash: disks.trash, beforePiece: isReading ? calm : losing)
        )

        // Assert
        let made = try FileManager.default.contentsOfDirectory(atPath: disks.there.appending(path: "shop").plainPath)
        for name in made {
            #expect(try disks.text("shop/\(name)") == "all of \(name)")
        }
        #expect(Set(outcome.failures.map(\.path)) == Set(names.filter { !made.contains($0) }.map { "shop/\($0)" }))
        #expect(outcome.failures.allSatisfy { $0.error is NotConnected })
        #expect(try disks.namesThere() == ["shop"])
    }

    @Test func cancellingKeepsWhatIsDone() async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        for number in 0 ..< 30 {
            try disks.write("all of file\(number)", to: disks.here.appending(path: "shop/file\(number)"))
        }
        let running = Mutex<Task<CopyOutcome, Never>?>(nil)
        let end = ScriptedEnd("a", trash: disks.trash) { _, piece in
            if piece == 40 {
                running.withLock { $0?.cancel() }
            }
        }

        // Act
        let start = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            for await _ in start.stream {
                break
            }
            return await FileCopier.copy(
            disks.requests(["shop"]), from: end, to: ScriptedEnd("b", trash: disks.trash)
        )
        }
        running.withLock { $0 = task }
        start.continuation.finish()
        let outcome = await task.value

        // Assert
        #expect(outcome.wasCancelled && outcome.failures.isEmpty && outcome.canBeUndone)
        let made = try FileManager.default.contentsOfDirectory(atPath: disks.there.appending(path: "shop").plainPath)
        #expect(made.count < 30)
        for name in made {
            #expect(try disks.text("shop/\(name)") == "all of \(name)")
        }
    }
}
