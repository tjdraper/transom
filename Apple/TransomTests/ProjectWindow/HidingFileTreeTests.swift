import AppKit
import Testing
@testable import Transom
import TransomKit

/// A project's window that's never shown.
struct HidingFileTreeTests {
    private let controller: ProjectWindowController

    init() {
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)"),
            retrying: .whenTold
        ) { throw CancellationError() }
        let runner = Runner(id: "test", name: "Test", paired: nil, client: client)
        let project = OpenProject(Project(id: "p_1", path: "/shop", name: "shop"), on: runner)
        controller = ProjectWindowController(project: project)
    }

    @Test func theMenuHidesAndShowsTheTree() {
        // Arrange
        let item = NSMenuItem(
            title: "", action: #selector(ProjectWindowController.toggleFileTree(_:)), keyEquivalent: ""
        )
        item.target = controller
        let menu = NSMenu()
        menu.addItem(item)

        // Act
        menu.update()
        let shown = (item.title, item.isEnabled)
        controller.split.splitViewItems[0].isCollapsed = true
        menu.update()

        // Assert
        #expect(shown == ("Hide File Tree", true))
        #expect((item.title, item.isEnabled) == ("Show File Tree", true))
    }

    @Test func theToolbarsButtonWorksWithTheTreeHidden() throws {
        // Arrange
        let toolbar = try #require(controller.window?.toolbar)
        let item = try #require(controller.toolbar(
            toolbar, itemForItemIdentifier: .init("fileTree"), willBeInsertedIntoToolbar: false
        ))
        controller.split.splitViewItems[0].isCollapsed = true

        // Act
        item.validate()

        // Assert
        #expect(item.isEnabled)
        #expect(item.target === controller)
        #expect(item.action == #selector(ProjectWindowController.toggleFileTree(_:)))
    }
}
