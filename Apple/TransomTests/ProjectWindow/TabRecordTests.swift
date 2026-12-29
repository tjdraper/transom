import Foundation
import Testing
@testable import Transom

struct TabRecordTests {
    @Test func aTabComesBackFromWhatItRecorded() throws {
        // Arrange
        let record = TabRecord(
            runnerID: "this-mac", projectID: "p_1", projectPath: "/shop", projectName: "shop", path: "/shop/日本.php",
            position: EditorPosition(head: .init(line: 3, column: 2), topLine: 1), isPinned: true, isInFront: true,
            tree: TreeState(expanded: ["/shop/src"], selected: "/shop/src", width: 300, isCollapsed: true)
        )
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)

        // Act
        record.encode(into: archiver)
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)

        // Assert
        #expect(TabRecord(from: unarchiver) == record)
    }

    @Test func damagedStateIsRefused() throws {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.encode(Data("{".utf8) as NSData, forKey: "TransomTab")
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        #expect(TabRecord(from: unarchiver) == nil)
    }
}
