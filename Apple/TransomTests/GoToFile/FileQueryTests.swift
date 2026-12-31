import Foundation
import Testing
@testable import Transom

struct FileQueryTests {
    struct Example {
        let typed: String
        let name: String
        var line: Int64?
        var column: Int64?
    }

    @Test(arguments: [
        Example(typed: "Cart.php", name: "Cart.php"),
        Example(typed: " Cart.php:42 ", name: "Cart.php", line: 41, column: 0),
        Example(typed: "Cart.php:42:7", name: "Cart.php", line: 41, column: 6),
        Example(typed: "Cart.php:", name: "Cart.php"),
        Example(typed: "Cart.php:42:", name: "Cart.php", line: 41, column: 0),
        Example(typed: ":12", name: "", line: 11, column: 0),
        Example(typed: "Cart:total", name: "Cart:total"),
        Example(typed: "Cart.php:0", name: "Cart.php", line: 0, column: 0),
        Example(typed: "/shop/src/Cart.php:3", name: "src/Cart.php", line: 2, column: 0),
        Example(typed: "a:1:2:3", name: "a:1", line: 1, column: 2),
        Example(typed: "", name: ""),
    ])
    func aLineCanFollowTheName(_ example: Example) {
        let query = FileQuery(example.typed, inProjectAt: "/shop")
        #expect(query.name == example.name)
        #expect(query.place?.line == example.line && query.place?.column == example.column)
    }

    @Test func whatWasTypedIsMarkedInTheNameAndTheFolder() {
        // Act. "ém" and "Ca", counted in bytes of the whole path.
        let file = ListedFile("/shop/thémes/Cart.php", inProjectAt: "/shop", typed: [8 ..< 11, 14 ..< 16])

        // Assert
        #expect(file.name.string == "Cart.php" && file.folder.string == "thémes")
        #expect(file.name.parts.filter(\.isTyped).map(\.text) == ["Ca"])
        #expect(file.folder.parts.filter(\.isTyped).map(\.text) == ["ém"])
    }

    @Test func aFileOfTheProjectsOwnFolderHasNone() {
        let file = ListedFile("/shop/a.php", inProjectAt: "/shop", typed: [6 ..< 7])
        #expect(file.name.string == "a.php" && file.folder.string.isEmpty)
        #expect(file.name.parts.first == TypedText.Part(text: "a", isTyped: true))
    }

    @Test func recentFilesHaveTheLatestFirst() {
        // Arrange
        var recent = RecentFiles()

        // Act
        ["/shop/a", "/shop/b/c", "/shop/a", "/shop/d"].forEach { recent.add($0) }
        recent.moved("/shop/b", to: "/shop/e")

        // Assert
        #expect(recent.paths == ["/shop/d", "/shop/a", "/shop/e/c"])
        recent.remove("/shop/e")
        #expect(recent.paths == ["/shop/d", "/shop/a"])
    }
}
