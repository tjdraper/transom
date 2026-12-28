#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Composes Japanese and picks an accent the way the system's input methods do, without turning one on.
final class MacInputCheck {
    private let editor = MacEditorView(model: EditorModel())
    private var hasPassed = true
    private let nowhere = NSRange(location: NSNotFound, length: 0)
    private var document: transom.Document { editor.model.document }
    private var text: String { String(document.string()) }

    func run() -> Bool {
        let window = MacAppDelegate.makeWindow(title: "Input check")
        window.contentView = editor
        window.layoutIfNeeded()
        let canvas = editor.canvas
        document.setText(std.string("one\ntwo\n"), .PlainText)
        let end = transom.ByteOffset(value: 3)
        document.setSelection(end, end)
        editor.refresh()

        canvas.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        canvas.setMarkedText("にほんご", selectedRange: NSRange(location: 4, length: 0), replacementRange: nowhere)
        expect("composing shows in place", text == "oneにほんご\ntwo\n")
        expect("the marked range covers it", canvas.markedRange() == NSRange(location: 3, length: 4))
        let first = canvas.firstRect(forCharacterRange: NSRange(location: 3, length: 1), actualRange: nil)
        let last = canvas.firstRect(forCharacterRange: NSRange(location: 6, length: 1), actualRange: nil)
        expect("candidates can follow the text", first.width > 5 && last.minX > first.minX)
        canvas.insertText("日本語", replacementRange: nowhere)
        expect("committing leaves the text", text == "one日本語\ntwo\n" && !canvas.hasMarkedText())
        document.undo()
        expect("undo removes it in one step", text == "one\ntwo\n")

        canvas.insertText("e", replacementRange: nowhere)
        canvas.insertText("é", replacementRange: NSRange(location: 3, length: 1))
        expect("the accent popover replaces the letter", text == "oneé\ntwo\n")

        document.addCursor(transom.ByteOffset(value: 9))
        canvas.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        canvas.insertText("化", replacementRange: nowhere)
        expect("committing types at every cursor", text == "oneé化\ntwo化\n")
        return hasPassed
    }

    private func expect(_ what: String, _ isTrue: Bool) {
        print("\(isTrue ? "ok" : "FAILED"): \(what)")
        hasPassed = hasPassed && isTrue
    }
}
#endif
