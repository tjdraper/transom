import XCTest

/// Drives the editor by touch. Each test takes screenshots, for looking at what it did.
@MainActor
final class TouchEditorTests: XCTestCase {
    private let app = XCUIApplication()
    private var editor: XCUIElement { app.descendants(matching: .any)["Editor"].firstMatch }
    private var text: String { editor.value as? String ?? "" }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func open(_ file: String) {
        app.launchArguments = [file]
        app.launch()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
    }

    private func keepScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The middle of a row, counted from the top of the editor.
    private func row(_ row: CGFloat, x: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 116 + 20 * row + 10))
    }

    /// On the keys themselves, since `typeText` only types into the system's own text views.
    private func type(_ letters: String) {
        for letter in letters {
            app.keys[String(letter)].firstMatch.tap()
        }
    }

    func testTypingUndoAndCursors() {
        open("sample.php")
        row(0, x: 300).tap()
        type("typed")
        keepScreenshot("typed")
        XCTAssertTrue(text.contains("<?phptyped"))
        app.buttons["Add cursor below"].firstMatch.tap()
        app.buttons["Add cursor below"].firstMatch.tap()
        type("xy")
        keepScreenshot("three cursors")
        app.buttons["Undo"].firstMatch.tap()
        app.buttons["Undo"].firstMatch.tap()
        keepScreenshot("undone")
        XCTAssertFalse(text.contains("typed"))
    }

    func testSelectingByTouch() {
        open("sample.php")
        row(11, x: 180).doubleTap()
        sleep(1)
        keepScreenshot("word selected")
        row(6, x: 180).press(forDuration: 0.8, thenDragTo: row(9, x: 260))
        keepScreenshot("long press and drag")
    }

    func testFoldingAndWrapping() {
        open("sample.php")
        row(12, x: 44).tap()
        keepScreenshot("folded")
        app.navigationBars.buttons.element(boundBy: 1).tap()
        keepScreenshot("wrapped")
    }

    func testScrolling() {
        open("tcpdf-25k.php")
        for _ in 0..<3 {
            row(14, x: 200).press(forDuration: 0.01, thenDragTo: row(1, x: 200), withVelocity: .fast, thenHoldForDuration: 0)
        }
        sleep(1)
        keepScreenshot("scrolled")
        XCTAssertFalse(text.contains("<?php"))
    }
}
