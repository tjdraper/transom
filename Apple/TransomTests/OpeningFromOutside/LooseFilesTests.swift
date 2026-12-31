import AppKit
import Testing
@testable import Transom
import TransomKit

/// Files in no project, in a view that's never in a window, for a runner that can't be reached.
struct LooseFilesTests {
    private let runner: Runner
    private let loose: LooseFiles
    private let area: EditorArea

    init() {
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)"),
            retrying: .whenTold
        ) { throw CancellationError() }
        runner = Runner(id: "test", name: "Test", paired: nil, client: client)
        loose = LooseFiles(on: runner)
        area = EditorArea(workspace: loose)
        area.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 900)
    }

    @Test func theyBelongToNoProject() {
        // Arrange
        let project = OpenProject(Project(id: "p_1", path: "/shop", name: "shop"), on: runner)
        let projectArea = EditorArea(workspace: project)

        // Act
        area.open("/etc/hosts")
        projectArea.open("/shop/a.php")

        // Assert
        #expect(loose.openFiles.map(\.path) == ["/etc/hosts"])
        #expect(project.openFiles.map(\.path) == ["/shop/a.php"])
        #expect(loose.openProject == nil && loose.projectID == nil && loose.title == nil)
    }

    @Test func theUnsavedOnesAreCountedOnceClosedToo() throws {
        let listed = Data(#"[{"documentId": "doc_1", "path": "/etc/hosts", "version": 3, "conflicts": 1}]"#.utf8)
        loose.unsaved = try JSONDecoder().decode([UnsavedDocument].self, from: listed)
        #expect(loose.unsavedPaths == ["/etc/hosts"])
        #expect(loose.conflictedPaths == ["/etc/hosts"])
    }

    @Test func aCommandIsToldOnlyOnceTheLastTabIsClosed() throws {
        // Arrange
        let tab = area.open("/shop/.git/COMMIT_EDITMSG")
        let file = try #require(tab.file)
        file.commands = ["o_1"]
        area.splitCopying(tab, to: .right)

        // Act
        area.close(area.parts[1].tabs[0])
        let after = file.commands
        area.close(area.parts[0].tabs[0])

        // Assert
        #expect(after == ["o_1"])
        #expect(file.commands.isEmpty)
        #expect(runner.files.all.isEmpty)
    }

    @Test func nothingIsAskedWhenNothingIsUnsaved() throws {
        let tab = area.open("/shop/.git/COMMIT_EDITMSG")
        let file = try #require(tab.file)
        file.commands = ["o_1"]
        #expect(!file.needsDecision(closing: [tab]))
    }
}
