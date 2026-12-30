import Foundation
import Testing
@testable import Transom
import TransomKit

struct CopyConflictTests {
    @Test func eachAnswerIsFollowed() async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        let names = ["both.txt", "new", "over", "skip"]
        for name in names {
            try disks.write("mine", to: disks.here.appending(path: name))
            if name != "new" {
                try disks.write("theirs", to: disks.there.appending(path: name))
            }
        }
        try disks.write("theirs too", to: disks.there.appending(path: "both copy.txt"))
        let answers = Answers([.keepBoth, .replace, .skip].map { CopyDecision(answer: $0, isForAll: false) })

        // Act
        let outcome = await FileCopier.copy(
            disks.requests(names), from: ScriptedEnd("a", trash: disks.trash), to: ScriptedEnd("b", trash: disks.trash),
            answers
        )

        // Assert
        #expect(outcome.failures.isEmpty)
        #expect(outcome.placed.map(\.lastPathComponent) == ["both copy 2.txt", "new", "over"])
        #expect(answers.asked.map(\.name) == ["both.txt", "over", "skip"])
        #expect(answers.asked.map(\.others) == [3, 1, 0])
        let want = ["both.txt": "theirs", "both copy.txt": "theirs too", "both copy 2.txt": "mine", "new": "mine",
                    "over": "mine", "skip": "theirs"]
        #expect(try disks.namesThere() == want.keys.sorted())
        for (name, text) in want {
            #expect(try disks.text(name) == text)
        }
        let trashed = try FileManager.default.contentsOfDirectory(at: disks.trash, includingPropertiesForKeys: nil)
        #expect(try trashed.map { try String(contentsOf: $0, encoding: .utf8) } == ["theirs"])
    }

    @Test func oneAnswerCanCountForTheRest() async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        for name in ["a", "b", "c"] {
            try disks.write("mine", to: disks.here.appending(path: name))
            try disks.write("theirs", to: disks.there.appending(path: name))
        }
        let answers = Answers([CopyDecision(answer: .replace, isForAll: true)])

        // Act
        _ = await FileCopier.copy(
            disks.requests(["a", "b", "c"]), from: ScriptedEnd("a", trash: disks.trash),
            to: ScriptedEnd("b", trash: disks.trash), answers
        )

        // Assert
        #expect(answers.asked.count == 1)
        #expect(try ["a", "b", "c"].map(disks.text) == ["mine", "mine", "mine"])
    }

    @Test func whatChangedSinceTheAnswerIsAskedAboutAgain() async throws {
        // Arrange. Something is written there after the person said to replace what they saw.
        let disks = try Disks()
        defer { disks.remove() }
        try disks.write("mine", to: disks.here.appending(path: "notes"))
        let theirs = disks.there.appending(path: "notes")
        try disks.write("theirs", to: theirs)
        let end = ScriptedEnd("a", trash: disks.trash) { _, piece in
            if piece == 0 {
                try Data("theirs, and newer".utf8).write(to: theirs)
            }
        }
        let answers = Answers([.replace, .skip].map { CopyDecision(answer: $0, isForAll: false) })

        // Act
        let outcome = await FileCopier.copy(
            disks.requests(["notes"]), from: end, to: ScriptedEnd("b", trash: disks.trash), answers
        )

        // Assert
        #expect(answers.asked.count == 2)
        #expect(outcome.placed.isEmpty && outcome.failures.isEmpty)
        #expect(try disks.text("notes") == "theirs, and newer")
    }

    @Test func whatHoldsTheSourceIsNeverReplaced() async throws {
        // Arrange. All on one computer: a folder into itself, one over what it's in, and one where it is.
        let disks = try Disks()
        defer { disks.remove() }
        let shop = disks.here.appending(path: "shop")
        try disks.write("kept", to: shop.appending(path: "shop/notes"))
        let end = ScriptedEnd("a", trash: disks.trash)
        let answers = Answers([CopyDecision(answer: .replace, isForAll: false)])
        let requests = [
            CopyRequest(source: shop.plainPath, folder: shop.appending(path: "shop").plainPath, name: "shop"),
            CopyRequest(source: shop.appending(path: "shop").plainPath, folder: disks.here.plainPath, name: "shop"),
            CopyRequest(
                source: shop.appending(path: "shop/notes").plainPath, folder: shop.appending(path: "shop").plainPath,
                name: "notes"
            ),
        ]

        // Act
        let outcome = await FileCopier.copy(requests, from: end, to: end, answers)

        // Assert
        #expect(outcome.failures.count == 1)
        #expect(answers.asked.map(\.canReplace) == [false])
        #expect(outcome.placed.map(\.lastPathComponent) == ["notes copy"])
        #expect(try Disks.contents(of: disks.here).keys.sorted() == [
            "shop", "shop/shop", "shop/shop/notes", "shop/shop/notes copy",
        ])
    }

    @Test func whatIsInARefusedFolderIsCopiedWhenItIsAskedForToo() async throws {
        // Arrange. The folder can't go into itself, and what's in it can.
        let disks = try Disks()
        defer { disks.remove() }
        let shop = disks.here.appending(path: "shop")
        try disks.write("one", to: shop.appending(path: "src/deep/one"))
        try disks.write("two", to: shop.appending(path: "src/two"))
        try disks.write("three", to: shop.appending(path: "three"))
        try disks.write("there", to: shop.appending(path: "target/there"))
        let end = ScriptedEnd("a", trash: disks.trash)
        let target = shop.appending(path: "target")
        let requests = [
            CopyRequest(source: shop.plainPath, folder: target.plainPath, name: "shop"),
            CopyRequest(source: shop.appending(path: "src").plainPath, folder: target.plainPath, name: "src"),
            CopyRequest(source: shop.appending(path: "three").plainPath, folder: target.plainPath, name: "three"),
        ]

        // Act
        let outcome = await FileCopier.copy(requests, from: end, to: end)

        // Assert
        #expect(outcome.failures.map(\.path) == ["shop"])
        #expect(outcome.placed.map(\.lastPathComponent) == ["src", "three"])
        #expect(try Disks.contents(of: target).keys.sorted() == [
            "src", "src/deep", "src/deep/one", "src/two", "there", "three",
        ])
    }

    @Test func withoutATrashAFolderIsNeverReplaced() async throws {
        // Arrange
        let disks = try Disks()
        defer { disks.remove() }
        try disks.write("mine", to: disks.here.appending(path: "shop/notes"))
        try disks.write("mine", to: disks.here.appending(path: "file"))
        try disks.write("theirs", to: disks.there.appending(path: "shop/notes"))
        try disks.write("theirs", to: disks.there.appending(path: "file"))
        let answers = Answers([])

        // Act
        _ = await FileCopier.copy(
            disks.requests(["shop", "file"]), from: ScriptedEnd("a", trash: disks.trash),
            to: ScriptedEnd("b", trash: disks.trash, hasTrash: false), answers
        )

        // Assert
        #expect(answers.asked.map(\.canReplace) == [false, true])
        #expect(answers.asked.map(\.isPermanent) == [true, true])
    }
}
