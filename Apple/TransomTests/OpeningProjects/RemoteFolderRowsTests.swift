import Testing
@testable import Transom
import TransomKit

struct RemoteFolderRowsTests {
    private static let entries = [
        FolderEntry(name: "test.php", kind: "file"), FolderEntry(name: "src", kind: "folder"),
        FolderEntry(name: "socket", kind: "other"), FolderEntry(name: "s\u{FFFD}", kind: "file", unusable: true),
        FolderEntry(name: "vendor", kind: "folder", ignored: true), FolderEntry(name: ".env", kind: "file"),
    ]

    private static func rows(_ typed: String, withFiles: Bool = true, fileName: String = "") -> RemoteFolderRows {
        RemoteFolderRows(entries, typed: TypedPath(typed), home: "/home/sam", withFiles: withFiles, fileName: fileName)
    }

    @Test func filesComeAfterFoldersAndOnlyWhenSaving() {
        let saving = Self.rows("~/shop/")
        #expect(saving.all.map(\.name) == ["..", "src", "vendor", "test.php"])
        #expect(saving.all.map(\.path) == ["/home/sam/", "~/shop/src/", "~/shop/vendor/", "~/shop/test.php"])
        #expect(saving.all.map(\.isFile) == [false, false, false, true])
        #expect(saving.all.map(\.isDimmed) == [false, false, true, false])
        #expect(Self.rows("~/shop/", withFiles: false).all.map(\.name) == ["..", "src", "vendor"])
    }

    @Test func aTypedFileNameNarrowsOnlyTheFiles() {
        #expect(Self.rows("~/shop/", fileName: "tphp").all.map(\.name) == ["test.php", "..", "src", "vendor"])
        #expect(Self.rows("~/shop/", fileName: "new.txt").all.map(\.name) == ["..", "src", "vendor"])
        #expect(Self.rows("~/shop/", fileName: ".e").all.first?.name == ".env")
        // Return saves under the name as it's typed.
        #expect(Self.rows("~/shop/", fileName: "te").highlighted(moved: nil) == nil)
    }

    @Test func returnUsesTheFirstMatchOfAStartedName() {
        #expect(Self.rows("~/shop/").highlighted(moved: nil) == nil)
        #expect(Self.rows("~/shop/").highlighted(moved: 2) == 2)
        #expect(Self.rows("~/shop/sr").highlighted(moved: nil) == 0)
        #expect(Self.rows("~/shop/src").highlighted(moved: nil) == nil)
        #expect(Self.rows("~/shop/te").all.map(\.name) == ["test.php"])
        #expect(Self.rows("~/shop/test.php").highlighted(moved: nil) == 0)
        #expect(Self.rows("~/shop/te", withFiles: false).highlighted(moved: nil) == nil)
        #expect(!Self.rows("~/shop/nothing").isMatched)
    }
}
