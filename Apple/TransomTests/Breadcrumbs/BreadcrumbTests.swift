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
        (500, [100, 100, 100, 100, 100]),
        (450, [100, 100, 50, 100, 100]),
        (400, [100, 80, 20, 100, 100]),
        (300, [100, 20, 20, 60, 100]),
        (150, [20, 20, 20, 20, 70]),
        (50, [20, 20, 20, 20, 20]),
    ])
    func theMiddleGivesWayFirst(_ room: Int, _ expected: [Int]) {
        // Act
        let widths = Breadcrumb.widths(Array(repeating: 100, count: 5), in: CGFloat(room), smallest: 20)

        // Assert
        #expect(widths == expected.map { CGFloat($0) })
    }
}
