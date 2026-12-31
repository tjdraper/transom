import Foundation
import Testing
@testable import Transom

struct BreadcrumbTests {
    private func paths(of file: String) -> [String] {
        Breadcrumb.parts(of: file, inProject: "My Shop", at: "/home/sam/shop").map { "\($0.name)=\($0.path)" }
    }

    @Test func aPathStartsAtTheProject() {
        #expect(paths(of: "/home/sam/shop/src/Cart.php") == [
            "My Shop=/home/sam/shop", "src=/home/sam/shop/src", "Cart.php=/home/sam/shop/src/Cart.php",
        ])
    }

    @Test func aFileOutsideHasItsWholePath() {
        #expect(paths(of: "/home/sam/shopping/list.md") == [
            "/=/", "home=/home", "sam=/home/sam", "shopping=/home/sam/shopping",
            "list.md=/home/sam/shopping/list.md",
        ])
    }

    @Test(arguments: [
        (540, 0),
        (539, 1),
        (460, 1),
        (459, 2),
        (350, 2),
        (349, 3),
        (240, 3),
        (239, 4),
        (50, 4),
    ])
    func theStartGivesWayFirstAndTheFileNever(_ room: Int, _ expected: Int) {
        // Act
        let hidden = Breadcrumb.hiddenCount(
            Array(repeating: 100, count: 5), in: CGFloat(room), spacing: 10, menuWidth: 20
        )

        // Assert
        #expect(hidden == expected)
    }

    @Test func aFileAloneIsNeverHidden() {
        #expect(Breadcrumb.hiddenCount([100], in: 50, spacing: 10, menuWidth: 20) == 0)
        #expect(Breadcrumb.hiddenCount([], in: 0, spacing: 10, menuWidth: 20) == 0)
    }
}
