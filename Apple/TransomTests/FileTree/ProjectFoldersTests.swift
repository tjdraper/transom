import Testing
@testable import Transom
import TransomKit

struct ProjectFoldersTests {
    /// A runner's folders, by path, each with what's in it.
    private final class Disk {
        var folders: [String: [FolderEntry]] = [:]
        private(set) var asked: [String] = []
        var letGo: [String] = []

        func list(_ request: FolderListRequest) throws -> FolderList {
            let listed: [JSONValue] = try request.folders.map { folder in
                asked.append(folder.path)
                var members: [String: JSONValue] = ["path": .string(folder.path)]
                if let entries = folders[folder.path] {
                    members["revision"] = .string("r_\(asked.count)")
                    members["entries"] = try JSONValue(encoding: entries)
                } else {
                    members["error"] = try JSONValue(encoding: RunnerError(code: .notFound, message: "It's gone."))
                }
                return .object(members)
            }
            return try JSONValue.object(["folders": .array(listed)]).decode(as: FolderList.self)
        }
    }

    private let disk = Disk()
    private let folders: ProjectFolders

    init() async throws {
        disk.folders = [
            "/shop": [FolderEntry(name: "src", kind: "folder"), FolderEntry(name: "a.php", kind: "file")],
            "/shop/src": [FolderEntry(name: "lib", kind: "folder")],
            "/shop/src/lib": [FolderEntry(name: "b.php", kind: "file")],
        ]
        folders = ProjectFolders(root: TreeItem(rootPath: "/shop", name: "shop")) { [disk] in
            try disk.list($0)
        } lettingGo: { [disk] in
            disk.letGo += $0.paths
        }
        #expect(await folders.item(at: "/shop/src/lib/b.php") != nil)
    }

    @Test func aFileThatsGoneLeavesTheTree() async {
        // Arrange
        disk.folders["/shop"]?.removeLast()

        // Act
        await folders.gone("/shop/a.php")

        // Assert
        #expect(folders.known(at: "/shop/a.php") == nil)
        #expect(folders.known(at: "/shop/src/lib/b.php") != nil)
    }

    @Test func aFolderThatsGoneLeavesTheTreeWithWhatWasInIt() async {
        // Arrange
        disk.folders = ["/shop": [FolderEntry(name: "a.php", kind: "file")]]

        // Act
        await folders.gone("/shop/src/lib/b.php")

        // Assert
        #expect(folders.root.children?.map(\.name) == ["a.php"])
    }

    @Test func marksGoToWhatsListedNowAndLater() async {
        // Arrange
        await folders.follow(folders.root)

        // Act
        folders.marked([
            MarkedFolder(path: "/shop", changed: ["src"], new: ["a.php", "later.php"]),
            MarkedFolder(path: "/elsewhere", changed: ["a.php"]),
        ])
        disk.folders["/shop"]?.append(FolderEntry(name: "later.php", kind: "file"))
        await folders.follow(folders.root)

        // Assert
        #expect(folders.known(at: "/shop/src")?.mark == .changed)
        #expect(folders.known(at: "/shop/a.php")?.mark == .new)
        #expect(folders.known(at: "/shop/later.php")?.mark == .new)
        #expect(folders.known(at: "/shop/src/lib")?.mark == nil)
    }

    @Test func aProjectThatsGoneIsAskedAboutOnce() async {
        // Arrange
        disk.folders = [:]
        let before = disk.asked.count

        // Act
        await folders.gone("/shop/a.php")

        // Assert
        #expect(folders.root.failure?.code == .notFound)
        #expect(disk.asked.count == before + 1)
    }
}
