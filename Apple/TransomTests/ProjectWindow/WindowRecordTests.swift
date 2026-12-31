import AppKit
import Testing
@testable import Transom

struct WindowRecordTests {
    private static let project = ProjectRecord(runnerID: "this-mac", id: "p_1", path: "/shop", name: "shop")

    private static let area = EditorAreaRecord.split(.init(
        isSideBySide: true, shares: [0.25, 0.75],
        parts: [
            .part(.init(
                tabs: [
                    .init(
                        path: "/shop/日本.php", position: EditorPosition(head: .init(line: 3, column: 2), topLine: 1),
                        isPinned: true
                    ),
                    .init(path: "/shop/a.php"),
                ],
                front: 1
            )),
            .part(.init(tabs: [.init(path: "/shop/a.php")], front: 0, isActive: true)),
        ]
    ))

    @Test func aProjectsWindowComesBackFromWhatItRecorded() throws {
        // Arrange
        let record = ProjectWindowRecord(
            project: Self.project,
            tree: TreeState(expanded: ["/shop/src"], selected: "/shop/src", width: 300, isCollapsed: true),
            area: Self.area, isInFront: true
        )
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)

        // Act
        record.encode(into: archiver)
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)

        // Assert
        #expect(ProjectWindowRecord(from: unarchiver) == record)
        #expect(FileWindowRecord(from: unarchiver) == nil)
    }

    @Test func aFileWindowComesBackFromWhatItRecorded() throws {
        // Arrange
        let record = FileWindowRecord(project: Self.project, area: Self.area)
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)

        // Act
        record.encode(into: archiver)
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)

        // Assert
        #expect(FileWindowRecord(from: unarchiver) == record)
    }

    @Test func aWindowOfFilesInNoProjectComesBackToo() throws {
        // Arrange
        let record = FileWindowRecord(project: nil, runnerID: "this-mac", area: Self.area)
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)

        // Act
        record.encode(into: archiver)
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)

        // Assert
        #expect(FileWindowRecord(from: unarchiver) == record)
    }

    @Test func damagedStateIsRefused() throws {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.encode(Data("{".utf8) as NSData, forKey: ProjectWindowRecord.key)
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        #expect(ProjectWindowRecord(from: unarchiver) == nil)
    }

    @Test func aProjectOpensAsATabOnlyWhenThereIsSomethingToJoin() {
        let front = NSWindow()
        #expect(ProjectPlacement.tab.isTab(beside: front))
        #expect(!ProjectPlacement.tab.isTab(beside: nil))
        #expect(!ProjectPlacement.window.isTab(beside: front))
    }
}
