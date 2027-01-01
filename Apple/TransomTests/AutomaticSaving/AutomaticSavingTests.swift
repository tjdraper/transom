import AppKit
import Testing
@testable import Transom
import TransomCore
import TransomKit

/// A file open in a window that's never on screen. Each test says what's on the disk afterwards, byte for byte.
@Suite(.serialized)
struct AutomaticSavingTests {
    private static let text = "one  \ntwo\nthree\t"
    private static let config = "root = true\n[*]\ntrim_trailing_whitespace = true\ninsert_final_newline = true\n"
    private static let nowhere = NSRange(location: NSNotFound, length: 0)

    private let disk: OneFileRunner
    private let runner: Runner
    private let controller: FileWindowController
    private let file: OpenFile
    private let canvas: EditorCanvas

    init() async throws {
        disk = OneFileRunner(text: Self.text, config: Self.config)
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)"),
            retrying: .whenTold
        ) { [disk] in disk.connect() }
        runner = Runner(id: "test", name: "Test", paired: nil, client: client)
        controller = FileWindowController(workspace: LooseFiles(on: runner))
        let tab = controller.area.open(OneFileRunner.path)
        let file = try #require(tab.file)
        self.file = file
        try await Self.waitUntil("it's open") { [runner] in file.isReady && tab.editor != nil && runner.isConnected }
        canvas = try #require(tab.editor).canvas
        file.automaticSaving.pause = .milliseconds(20)
        file.automaticSaving.onFailure = { error, _ in Issue.record(error) }
        file.readEditorConfig()
        try await Self.waitUntil("it has its .editorconfig") { file.editorConfig.saveRules().trimsLineEnds }
        try Settings.shared.changeDisplay { $0[.savesAutomatically] = true }
        let endOfSecondLine = transom.ByteOffset(value: 9)
        canvas.textView.setSelection(endOfSecondLine, endOfSecondLine)
    }

    private static func waitUntil(_ what: String, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, "waited too long: \(what)")
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Long enough for anything that was going to be saved.
    private func waitLonger() async throws {
        try await Task.sleep(for: .milliseconds(150))
    }

    private func type(_ typed: String) {
        canvas.insertText(typed, replacementRange: Self.nowhere)
    }

    private func compose(_ text: String) {
        canvas.setMarkedText(text, selectedRange: NSRange(location: 0, length: 1), replacementRange: Self.nowhere)
    }

    private func waitForSave(_ text: String) async throws {
        try await Self.waitUntil("\(text.debugDescription) is saved, not \(disk.now.disk.debugDescription)") {
            disk.now.disk == text && !file.isUnsaved
        }
    }

    // MARK: When it saves

    @Test func aPauseInTypingLeavesTheLineWithTheCursorAlone() async throws {
        type("! ")
        try await waitForSave("one\ntwo! \nthree\n")
        #expect(canvas.textView.primarySelection().head.value == 9, "the cursor is still after the space")
        #expect(String(file.document.string()) == "one\ntwo! \nthree\n")
    }

    @Test func itWaitsForThePause() async throws {
        file.automaticSaving.pause = .milliseconds(300)
        for letter in ["a", "b", "c", "d"] {
            type(letter)
            try await Task.sleep(for: .milliseconds(100))
            #expect(disk.now.saves == 0)
        }
        try await waitForSave("one\ntwoabcd\nthree\n")
        #expect(disk.now.saves == 1)
    }

    @Test func goingToAnotherTabDoesAllThatSavingDoes() async throws {
        file.automaticSaving.pause = .seconds(60)
        type("! ")
        controller.area.open("/shop/b.txt")
        try await waitForSave("one\ntwo!\nthree\n")
    }

    @Test func goingToAnotherTabFinishesWhatAPauseLeft() async throws {
        type("! ")
        try await waitForSave("one\ntwo! \nthree\n")
        controller.area.open("/shop/b.txt")
        try await waitForSave("one\ntwo!\nthree\n")
    }

    @Test func goingToAnotherWindowLeavesTheCursorAlone() async throws {
        file.automaticSaving.pause = .seconds(60)
        type("! ")
        controller.windowDidResignMain(Notification(name: NSWindow.didResignMainNotification))
        try await waitForSave("one\ntwo! \nthree\n")
    }

    @Test func closingTheTabSavesFirst() async throws {
        file.automaticSaving.pause = .seconds(60)
        type("! ")
        controller.area.close(try #require(controller.area.front))
        #expect(file.tabs.isEmpty)
        try await Self.waitUntil("it's saved") { disk.now.disk == "one\ntwo!\nthree\n" }
    }

    @Test func quittingWaitsForTheSave() async throws {
        file.automaticSaving.pause = .seconds(60)
        type("! ")
        await AutomaticSaving.finishBeforeQuitting([file])
        #expect(disk.now.disk == "one\ntwo!\nthree\n")
    }

    @Test func aFileThatACommandWaitsForIsSavedWithoutAsking() async throws {
        file.automaticSaving.pause = .seconds(60)
        file.commands = ["o_1"]
        type("! ")
        try await Self.waitUntil("it's unsaved") { file.isUnsaved }
        #expect(file.needsDecision(closing: file.tabs))
        #expect(await file.decideUnsaved(over: nil))
        #expect(disk.now.disk == "one\ntwo!\nthree\n")
    }

    @Test func undoGoesBackPastIt() async throws {
        type("!")
        try await waitForSave("one\ntwo!\nthree\n")
        canvas.undo(nil)
        #expect(String(file.document.string()) == Self.text)
        try await waitForSave(Self.text)
        #expect(file.document.canRedo(), "a save doesn't throw away what can be redone")
        canvas.redo(nil)
        try await waitForSave("one\ntwo!\nthree\n")
    }

    // MARK: When it doesn't

    @Test func nothingIsSavedWhileItIsOff() async throws {
        try Settings.shared.changeDisplay { $0[.savesAutomatically] = false }
        type("! ")
        controller.windowDidResignMain(Notification(name: NSWindow.didResignMainNotification))
        controller.area.open("/shop/b.txt")
        try await waitLonger()
        controller.area.close(try #require(controller.area.tabs.first))
        try await waitLonger()
        #expect(disk.now.disk == Self.text && disk.now.saves == 0)
    }

    @Test func aConflictWaitsForSomeone() async throws {
        // Arrange
        try disk.tell { contents in
            contents.conflicts = [
                Conflict(conflictID: "x_1", start: 0, end: 5, other: .text("1\n"), from: Source(kind: "file")),
            ]
        }
        try await Self.waitUntil("the conflict is here") { file.settling != nil }

        // Act
        type("!")
        controller.windowDidResignMain(Notification(name: NSWindow.didResignMainNotification))
        controller.area.open("/shop/b.txt")
        try await waitLonger()

        // Assert
        #expect(disk.now.disk == Self.text && disk.now.saves == 0)
        try disk.tell { $0.conflicts = [] }
        try await Self.waitUntil("it's saved once that's settled") { disk.now.disk == "one\ntwo!\nthree\n" }
    }

    @Test(arguments: [true, false])
    func aDeletedFileIsNotMadeAgain(isKnown: Bool) async throws {
        // Arrange
        disk.change { $0.disk = nil }
        if isKnown {
            try disk.tell { $0.isKnownDeleted = true }
            try await Self.waitUntil("the app knows") { file.isDeleted }
        }

        // Act
        type("!")
        try await waitLonger()
        controller.area.open("/shop/b.txt")
        try await waitLonger()

        // Assert
        #expect(disk.now.disk == nil)
        #expect(disk.now.saves == (isKnown ? 0 : 1))
        #expect(file.isDeleted && file.isUnsaved)
    }

    @Test func nothingIsSavedWhileTextIsComposed() async throws {
        // Arrange
        compose("に")

        // Act
        controller.windowDidResignMain(Notification(name: NSWindow.didResignMainNotification))
        try await waitLonger()

        // Assert
        #expect(disk.now.saves == 0 && file.document.isComposing())
        compose("日本")
        canvas.unmarkText()
        try await waitForSave("one\ntwo日本\nthree\n")
    }

    @Test func aScratchFileIsNeverSaved() async throws {
        try disk.tell { $0.isScratch = true }
        try await Self.waitUntil("it's one") { file.isScratch }
        type("!")
        controller.area.open("/shop/b.txt")
        try await waitLonger()
        #expect(disk.now.saves == 0)
    }

    @Test func itIsSavedOnceTheRunnerIsBack() async throws {
        // Arrange
        disk.now.connection?.close()
        try await Self.waitUntil("it's gone") { !runner.isConnected }

        // Act
        type("!")
        try await waitLonger()

        // Assert
        #expect(disk.now.saves == 0)
        runner.retry()
        try await waitForSave("one\ntwo!\nthree\n")
    }

    @Test func aFailureIsSaidOnce() async throws {
        // Arrange
        var said = 0
        file.automaticSaving.onFailure = { _, _ in said += 1 }
        disk.change { $0.refusal = .writeFailed }

        // Act
        for saves in 1 ... 3 {
            type("!")
            try await Self.waitUntil("save \(saves) is tried") { disk.now.saves == saves }
            try await waitLonger()
        }

        // Assert
        #expect(said == 1 && disk.now.saves == 3 && file.isUnsaved)
        #expect(disk.now.disk == Self.text)
        disk.change { $0.refusal = nil }
        type("!")
        try await waitForSave("one\ntwo!!!!\nthree\n")
        disk.change { $0.refusal = .writeFailed }
        type("!")
        try await Self.waitUntil("another failure is said") { said == 2 }
    }
}
