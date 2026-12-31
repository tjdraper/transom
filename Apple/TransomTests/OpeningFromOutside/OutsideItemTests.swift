import Foundation
import Testing
@testable import Transom

struct OutsideItemTests {
    private static let projects = ["/work/shop", "/work/shop/packages/cart", "/work/shopping"]

    private static func place(_ paths: String...) -> String? {
        OutsideItem(paths: paths, isFolder: false).place(among: projects).map { "\($0.folder) \($0.path)" }
    }

    @Test func aFileBelongsToTheInnermostProject() {
        #expect(Self.place("/work/shop/a.php") == "/work/shop /work/shop/a.php")
        let inner = "/work/shop/packages/cart"
        #expect(Self.place(inner + "/a.php") == "\(inner) \(inner)/a.php")
        #expect(Self.place("/work/shopping/a.php") == "/work/shopping /work/shopping/a.php")
    }

    @Test func aFileBesideAProjectIsNotInIt() {
        #expect(Self.place("/work/notes.txt") == nil)
        #expect(Self.place("/work/shop2/a.php") == nil)
        #expect(Self.place("/work/shop") == nil)
    }

    @Test func aLinkInAProjectIsTheProjectsOwnFile() {
        #expect(Self.place("/work/shop/link.php", "/work/shopping/a.php") == "/work/shop /work/shop/link.php")
        #expect(Self.place("/w/a.php", "/work/shop/a.php") == "/work/shop /work/shop/a.php")
    }

    @Test func everyPathOfAFileIsFound() async throws {
        // Arrange
        let made = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: made) }
        try FileManager.default.createDirectory(at: made.appending(path: "real/src"), withIntermediateDirectories: true)
        try Data("text".utf8).write(to: made.appending(path: "real/日本 a.txt"))
        let link = made.appending(path: "link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "real")
        try FileManager.default.createSymbolicLink(
            atPath: made.appending(path: "real/other.txt").path, withDestinationPath: "日本 a.txt"
        )
        let root = try #require(realpath(made.path, nil))
        defer { free(root) }
        let real = String(cString: root) + "/real"

        // Act
        let file = await OutsideItem.find(link + "/日本 a.txt")
        let inside = await OutsideItem.find(link + "/other.txt")
        let folder = await OutsideItem.find(real + "/src")
        let missing = await OutsideItem.find(real + "/gone.txt")

        // Assert
        #expect(file == OutsideItem(paths: [link + "/日本 a.txt", real + "/日本 a.txt"], isFolder: false))
        #expect(inside.paths == [link + "/other.txt", real + "/other.txt", real + "/日本 a.txt"])
        #expect(folder == OutsideItem(paths: [real + "/src"], isFolder: true))
        #expect(missing == OutsideItem(paths: [real + "/gone.txt"], isFolder: false))
    }
}
