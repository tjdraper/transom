import Testing
@testable import Transom
import TransomKit

struct TreeItemTests {
    private static func listed(_ entries: [FolderEntry]?, unchanged: Bool? = nil, error: RunnerError? = nil) throws
        -> ListedFolder {
        var members: [String: JSONValue] = ["path": .string("/shop"), "revision": .string("r_1")]
        members["entries"] = try entries.map { try JSONValue(encoding: $0) }
        members["unchanged"] = unchanged.map(JSONValue.bool)
        members["error"] = try error.map { try JSONValue(encoding: $0) }
        return try JSONValue.object(members).decode(as: ListedFolder.self)
    }

    private static func root(with entries: [FolderEntry]) throws -> TreeItem {
        let root = TreeItem(rootPath: "/shop", name: "shop")
        #expect(root.take(try listed(entries)))
        return root
    }

    @Test func foldersComeFirstAndNumbersInOrder() throws {
        let root = try Self.root(with: [
            FolderEntry(name: "file10.txt", kind: "file"), FolderEntry(name: "file2.txt", kind: "file"),
            FolderEntry(name: "src", kind: "folder"), FolderEntry(name: ".git", kind: "folder"),
        ])
        #expect(root.children?.map(\.name) == ["src", "file2.txt", "file10.txt"])
        #expect(root.children?.map(\.path) == ["/shop/src", "/shop/file2.txt", "/shop/file10.txt"])
    }

    @Test func whatsStillThereStaysTheSameItem() throws {
        // Arrange
        let root = try Self.root(with: [
            FolderEntry(name: "a", kind: "folder"), FolderEntry(name: "b", kind: "file"),
        ])
        let before = try #require(root.children)

        // Act. One is ignored now, and the other has become a folder.
        _ = root.take(try Self.listed([
            FolderEntry(name: "a", kind: "folder", ignored: true), FolderEntry(name: "b", kind: "folder"),
        ]))

        // Assert
        let after = try #require(root.children)
        #expect(after[0] === before[0])
        #expect(after[0].isIgnored)
        #expect(after[1] !== before[1])
    }

    @Test func newMarksReplaceTheOnesBefore() throws {
        // Arrange
        let root = try Self.root(with: [
            FolderEntry(name: "a", kind: "file"), FolderEntry(name: "b", kind: "file"),
            FolderEntry(name: "c", kind: "file"),
        ])
        #expect(root.take(MarkedFolder(path: "/shop", changed: ["a"], new: ["b"])).map(\.name) == ["a", "b"])

        // Act
        let changed = root.take(MarkedFolder(path: "/shop", new: ["b", "c"]))

        // Assert
        #expect(changed.map(\.name) == ["a", "c"])
        #expect(root.children?.map(\.mark) == [nil, .new, .new])
    }

    @Test func aFolderThatHasntChangedKeepsWhatItHad() throws {
        let root = try Self.root(with: [FolderEntry(name: "a", kind: "file")])
        #expect(try !root.take(Self.listed(nil, unchanged: true)))
        #expect(root.children?.count == 1)
    }

    @Test func aFolderThatCantBeListedSaysWhy() throws {
        let root = try Self.root(with: [FolderEntry(name: "a", kind: "file")])
        let refusal = RunnerError(code: .unreadable, message: "No.")
        #expect(try root.take(Self.listed(nil, error: refusal)))
        #expect(root.failure == refusal)
        #expect(root.children?.isEmpty == true)
    }

    @Test func whatCantBeOpenedIsMarked() throws {
        let root = try Self.root(with: [
            FolderEntry(name: "socket", kind: "other"), FolderEntry(name: "a\u{FFFD}", kind: "file", unusable: true),
        ])
        #expect(root.children?.contains(where: \.isUsable) == false)
    }

    @Test func pathsAreWorkedOutAsText() {
        #expect("/shop/src/a.php".parentPath == "/shop/src")
        #expect("/shop".parentPath == "/")
        #expect("/".parentPath == "/")
        #expect("/shop/src/a.php".lastPathComponent == "a.php")
        #expect("/".appendingPathComponent("shop") == "/shop")
        #expect("/shop/a".isInside("/shop"))
        #expect(!"/shopping/a".isInside("/shop"))
        #expect(!"/shop".isInside("/shop"))
        #expect("/shop/src/a".relative(to: "/shop") == "src/a")
        #expect("/shop/a".relative(to: "/") == "shop/a")
        #expect("/shop/src/a".moved(from: "/shop/src", to: "/shop/lib") == "/shop/lib/a")
        #expect("/shop/src".moved(from: "/shop/src", to: "/shop/lib") == "/shop/lib")
        #expect("/shop/srcs/a".moved(from: "/shop/src", to: "/shop/lib") == nil)
    }

    @Test(arguments: ["", ".", "..", "a/b", "a\0"])
    func aNameThatCantBeUsedIsRefused(_ name: String) {
        #expect(!FileName.isUsable(name))
    }
}
