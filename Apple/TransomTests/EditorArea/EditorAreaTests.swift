import AppKit
import Testing
@testable import Transom
import TransomKit

/// Editors in a view that's never in a window, for a runner that can't be reached.
struct EditorAreaTests {
    private let project: OpenProject
    private let area: EditorArea

    init() {
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)"),
            retrying: .whenTold
        ) { throw CancellationError() }
        let runner = Runner(id: "test", name: "Test", paired: nil, client: client)
        project = OpenProject(Project(id: "p_1", path: "/shop", name: "shop"), on: runner)
        area = EditorArea(workspace: project)
        area.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 900)
    }

    /// Each part's files, with a star before the one in front.
    private var shown: [[String]] {
        area.parts.map { part in
            part.tabs.map { ($0 === part.front ? "*" : "") + $0.path.lastPathComponent }
        }
    }

    private func tab(_ name: String, in part: Int = 0) throws -> FileTab {
        try #require(area.parts[part].tab(showing: "/shop/" + name))
    }

    @discardableResult
    private func open(_ names: String...) -> FileTab? {
        names.map { area.open("/shop/" + $0) }.last
    }

    // MARK: Scratch files

    @Test func aScratchFileIsNeverUnsavedAndComesBackAsOne() throws {
        // Arrange
        let scratch = EditorAreaRecord.ScratchRecord(language: "json")
        let record = EditorAreaRecord.part(.init(
            tabs: [.init(path: "/data/Scratch/Scratch 1", scratch: scratch), .init(path: "/shop/a")], front: 1
        ))

        // Act
        area.restore(record)

        // Assert
        #expect(area.tabs.map(\.isScratch) == [true, false])
        #expect(area.tabs.map(\.isUnsaved) == [false, false])
        guard case let .part(again) = area.record else {
            Issue.record("it has splits")
            return
        }
        #expect(again.tabs.map(\.scratch) == [scratch, nil])
        area.active.show(area.tabs[0])
        #expect(area.tabs[0].scratchRecord == scratch)
    }

    @Test func aDiscardedTabCannotBeOpenedAgain() throws {
        open("a", "b")
        area.discard(try tab("b"))
        #expect(shown == [["*a"]])
        #expect(!ProjectWindows.shared.canReopenTab(in: project))
    }

    // MARK: Tabs

    @Test func aFileHasOneTabInAPart() throws {
        open("a", "b", "a")
        #expect(shown == [["*a", "b"]])
        #expect(project.runner.files.all.count == 2)
    }

    @Test func aNewTabGoesAfterTheOneInFront() throws {
        open("a", "b", "a", "c")
        #expect(shown == [["a", "*c", "b"]])
    }

    @Test func closingATabShowsTheNextAndClosesItsFile() throws {
        // Arrange
        open("a", "b", "c", "b")

        // Act
        area.close(try tab("b"))

        // Assert
        #expect(shown == [["a", "*c"]])
        #expect(project.runner.files.all.map(\.path) == ["/shop/a", "/shop/c"])
    }

    @Test func pinnedTabsStayFirst() throws {
        // Arrange
        open("a", "b", "c")
        let part = area.active

        // Act
        part.setPinned(true, try tab("c"))
        part.setPinned(true, try tab("b"))
        part.move(try tab("a"), to: 0)
        part.move(try tab("c"), to: 3)
        open("d")

        // Assert
        #expect(shown == [["b", "c", "*d", "a"]])
    }

    // MARK: Shortcuts on tabs

    /// What VoiceOver says for each tab of a part.
    private func spoken(in part: Int = 0) -> [String?] {
        area.parts[part].tabBar.accessibilityTabs()?.map { ($0 as? FileTabView)?.accessibilityLabel() } ?? []
    }

    @Test func theFirstEightTabsAndTheLastHaveAShortcut() {
        // Act and assert
        open("a", "b", "c")
        #expect(spoken() == ["a, ⌥⌘1", "b, ⌥⌘2", "c, ⌥⌘3"])
        open("d", "e", "f", "g", "h")
        #expect(spoken().last == "h, ⌥⌘8")
        open("i", "j")
        #expect(spoken().suffix(3) == ["h, ⌥⌘8", "i", "j, ⌥⌘9"])
    }

    @Test func aTabsShortcutFollowsItsPlace() throws {
        open("a", "b")
        area.active.setPinned(true, try tab("b"))
        #expect(spoken() == ["b, ⌥⌘1, pinned", "a, ⌥⌘2"])
        area.close(try tab("b"))
        #expect(spoken() == ["a, ⌥⌘1"])
    }

    @Test func onlyThePartBeingUsedShowsShortcuts() throws {
        // Act and assert
        area.splitCopying(try #require(open("a")), to: .right)
        #expect(spoken() == ["a"] && spoken(in: 1) == ["a, ⌥⌘1"])
        area.activate(area.parts[0])
        #expect(spoken() == ["a, ⌥⌘1"] && spoken(in: 1) == ["a"])
        area.close(try tab("a"))
        #expect(spoken() == ["a, ⌥⌘1"])
    }

    @Test func aTabHasTheShortcutItsCommandHasNow() throws {
        // Arrange
        let first = try #require(Command.withID("fileTab.1")), second = try #require(Command.withID("fileTab.2"))
        defer {
            try? Settings.shared.changeShortcuts([(first, nil), (second, nil)])
            try? Settings.shared.changeDisplay { $0[.tabShortcuts] = true }
        }
        open("a", "b")

        // Act and assert
        try Settings.shared.changeShortcuts([(first, ["ctrl+1", "f5"].compactMap { Shortcut($0) }), (second, [])])
        area.active.tabBar.update()
        #expect(spoken() == ["a, ⌃1", "b"])
        try Settings.shared.changeDisplay { $0[.tabShortcuts] = false }
        area.active.tabBar.update()
        #expect(spoken() == ["a", "b"])
    }

    // MARK: Splits

    @Test func splittingShowsTheSameFileOnBothSides() throws {
        // Act
        area.splitCopying(try #require(open("a")), to: .right)
        area.splitCopying(try tab("a", in: 1), to: .bottom)

        // Assert
        #expect(shown == [["*a"], ["*a"], ["*a"]])
        #expect(area.active === area.parts[2])
        let files = area.tabs.compactMap(\.file)
        #expect(files.count == 3 && files.allSatisfy { $0 === files[0] })
        #expect(files[0].tabs.count == 3)
        #expect(area.parts.map(\.frame.width) == [600, 599, 599])
    }

    @Test func closingAPartsLastTabGivesItsRoomToTheOthers() throws {
        // Arrange
        area.splitCopying(try #require(open("a")), to: .right)
        area.splitCopying(try tab("a", in: 1), to: .bottom)

        // Act
        area.close(try tab("a", in: 2))
        area.close(try tab("a", in: 1))

        // Assert. The file is still open, in the part that's left.
        #expect(shown == [["*a"]])
        #expect(area.parts[0].frame.size == area.view.bounds.size)
        #expect(project.runner.files.all.count == 1)
        #expect(area.active === area.parts[0])

        area.close(try tab("a"))
        #expect(shown == [[]])
        #expect(project.runner.files.all.isEmpty)
    }

    @Test func aSplitInsideOneThatGoesTheSameWayJoinsIt() throws {
        // Arrange. Three side by side in the middle row of three.
        area.splitCopying(try #require(open("a")), to: .right)
        area.splitCopying(try tab("a", in: 1), to: .bottom)
        area.splitCopying(try tab("a", in: 2), to: .right)

        // Act. Without the one above them, the last two belong to the outer split.
        area.close(try tab("a", in: 1))

        // Assert
        guard case let .split(split) = area.record else {
            Issue.record("There's no split")
            return
        }
        #expect(split.isSideBySide && split.shares == [0.5, 0.25, 0.25])
        #expect(split.parts.count == 3 && shown.count == 3)
    }

    @Test func aPartIsSplitOnlyWithRoomForTwo() throws {
        area.view.setFrameSize(NSSize(width: 300, height: 900))
        open("a")
        #expect(!area.active.hasRoomToSplit(to: .right))
        #expect(area.active.hasRoomToSplit(to: .bottom))
    }

    // MARK: Dropping

    @Test func aTabMovesToAnotherPart() throws {
        // Arrange
        open("a", "b")
        area.splitCopying(try tab("b"), to: .right)

        // Act
        let moved = try tab("a")
        area.drop(moved, on: area.parts[1], at: nil, copies: false, index: 0)

        // Assert
        #expect(shown == [["*b"], ["*a", "b"]])
        #expect(area.parts[1].front === moved)
    }

    @Test func aTabDroppedWhereItsFileIsAlreadyLeavesOne() throws {
        // Arrange
        open("a", "b")
        area.splitCopying(try tab("b"), to: .right)

        // Act
        area.drop(try tab("b"), on: area.parts[1], at: nil, copies: false)

        // Assert
        #expect(shown == [["*a"], ["*b"]])
        #expect(project.runner.files.all.count == 2)
        #expect(area.parts[1].front?.file?.tabs.count == 1)
    }

    @Test func aTabDroppedByAnEdgeGetsAPartThere() throws {
        // Act
        open("a", "b")
        area.drop(try tab("b"), on: area.parts[0], at: .left, copies: false)

        // Assert
        #expect(shown == [["*b"], ["*a"]])
    }

    @Test func aPartsOnlyTabDroppedByItsOwnEdgeShowsOnBothSides() throws {
        open("a")
        area.drop(try tab("a"), on: area.parts[0], at: .top, copies: false)
        #expect(shown == [["*a"], ["*a"]])
    }

    @Test func filesFromTheTreeOpenInThePartTheyreDroppedOn() throws {
        // Arrange
        open("a", "b")
        area.splitCopying(try tab("b"), to: .right)

        // Act. One of them has a tab there already.
        area.drop(["/shop/c", "/shop/a"], on: area.parts[0], at: nil, index: 0)

        // Assert
        #expect(shown == [["c", "*a", "b"], ["*b"]])
        #expect(area.active === area.parts[0])
    }

    @Test func filesFromTheTreeDroppedByAnEdgeGetAPartThere() {
        open("a")
        area.drop(["/shop/b", "/shop/c"], on: area.parts[0], at: .left)
        #expect(shown == [["b", "*c"], ["*a"]])
    }

    @Test func anEdgeIsNearOnlyByASide() {
        let rect = NSRect(x: 0, y: 40, width: 400, height: 400)
        #expect(EditorEdge.near(NSPoint(x: 20, y: 240), in: rect) == .left)
        #expect(EditorEdge.near(NSPoint(x: 380, y: 240), in: rect) == .right)
        #expect(EditorEdge.near(NSPoint(x: 200, y: 50), in: rect) == .top)
        #expect(EditorEdge.near(NSPoint(x: 200, y: 430), in: rect) == .bottom)
        #expect(EditorEdge.near(NSPoint(x: 200, y: 240), in: rect) == nil)
        #expect(EditorEdge.near(NSPoint(x: 200, y: 10), in: rect) == nil)
        #expect(EditorEdge.bottom.half(of: rect) == NSRect(x: 0, y: 240, width: 400, height: 200))
    }

    // MARK: Relaunching

    @Test func everythingComesBackAsItWas() throws {
        // Arrange
        let position = EditorPosition(head: .init(line: 9, column: 1), topLine: 4, rowInTopLine: 0.5)
        let record = EditorAreaRecord.split(.init(
            isSideBySide: true, shares: [0.25, 0.75],
            parts: [
                .part(.init(
                    tabs: [.init(path: "/shop/a", position: position, isPinned: true), .init(path: "/shop/b")],
                    front: 1
                )),
                .split(.init(
                    isSideBySide: false, shares: [0.5, 0.5],
                    parts: [
                        .part(.init(tabs: [.init(path: "/shop/a")], front: 0, isActive: true)),
                        .part(.init(tabs: [.init(path: "/shop/c")], front: 0)),
                    ]
                )),
            ]
        ))

        // Act
        area.restore(record)

        // Assert. Only the files in front are open.
        #expect(area.record == record)
        #expect(area.parts[0].frame.width == 300)
        #expect(Set(project.runner.files.all.map(\.path)) == ["/shop/a", "/shop/b", "/shop/c"])
        #expect(try tab("a").file == nil)
        #expect(area.active === area.parts[1])
    }

    @Test func aMovedFilesTabFollowsItBeforeItsOpened() throws {
        area.restore(.part(.init(tabs: [.init(path: "/shop/src/a"), .init(path: "/shop/b")], front: 1)))
        area.tabs[0].moved("/shop/src", to: "/shop/lib")
        #expect(area.tabs[0].path == "/shop/lib/a")
    }
}
