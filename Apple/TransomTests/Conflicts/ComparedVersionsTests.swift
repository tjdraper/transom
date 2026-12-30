import Foundation
import Testing
@testable import Transom
import TransomCore
import TransomKit

struct ComparedVersionsTests {
    private static let mine = "top\none\nsame\ntwo\nend\n"

    private static func versions(_ text: String = mine, other: String = "1\nsame\n2\n") throws -> ComparedVersions {
        let start = ByteOffset(endOf: "top\n")
        let conflict = Conflict(
            conflictID: "x_1", start: start, end: ByteOffset(endOf: text) - ByteOffset(endOf: "end\n"),
            other: .text(other), from: Source(kind: "file")
        )
        return ComparedVersions(
            DocumentText(text), try #require(ConflictsToSettle(in: [conflict])), language: transom.Language()
        )
    }

    private static func made(_ versions: ComparedVersions) throws -> String {
        try versions.text.applying(versions.chosenChanges).string
    }

    @Test func whatsChosenIsMade() throws {
        // Arrange
        let versions = try Self.versions()
        #expect(versions.changes.count == 2 && !versions.isAllChosen)

        // Act and assert
        versions.choose(.Theirs, for: 0)
        versions.choose(.Both, for: 1)
        #expect(versions.isAllChosen)
        #expect(try Self.made(versions) == "top\n1\nsame\ntwo\n2\nend\n")
        versions.choose(.Mine, for: 0)
        versions.choose(.Mine, for: 1)
        #expect(versions.chosenChanges.isEmpty)
    }

    @Test func choicesStayWithWhatHasntChanged() throws {
        // Arrange
        let old = try Self.versions()
        old.choose(.Theirs, for: 0)
        old.choose(.Theirs, for: 1)

        // Act. The file changed again, and only in the second one.
        let new = try Self.versions(other: "1\nsame\nzwei\n")
        new.takeChoices(from: old)

        // Assert
        #expect(new.choices == [.Theirs, .Undecided])
    }

    @Test func onlyWhatDiffersInALineIsMarked() {
        func marked(_ line: String, _ other: String) -> String {
            (line as NSString).substring(with: ComparedLine.differing(line as NSString, other as NSString))
        }
        #expect(marked("let a = 1;", "let b = 1;") == "a")
        #expect(marked("call(one)", "call()") == "one")
        #expect(marked("call()", "call(one)").isEmpty)
        #expect(marked("    one", "    two").isEmpty)
        #expect(marked("a 👍🏻 b", "a 👍🏿 b") == "👍🏻")
    }

    @Test func neitherSideIsMineBetweenTwoDevices() throws {
        let device = Source(kind: "device", name: "Laptop")
        let conflict = Conflict(conflictID: "x_1", start: 0, end: 4, other: .text("1\n"), from: device)
        let names = ConflictNames(try #require(ConflictsToSettle(in: [conflict])))
        #expect(names.keepMine == "Keep What’s Here" && names.useTheirs == "Use Laptop’s")
        #expect(names.explanation == "The same lines were also changed on Laptop.")
    }
}
