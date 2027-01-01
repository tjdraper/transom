#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// The commands that go by what's on screen here, and so do something else than in the code.
extension MarkdownEditingView {
    // MARK: Undo and the pasteboard

    @objc func undo(_: Any?) {
        editing?.run(#selector(EditorCanvas.undo(_:)))
    }

    @objc func redo(_: Any?) {
        editing?.run(#selector(EditorCanvas.redo(_:)))
    }

    @objc func formatMarkdown(_ sender: Any?) {
        editing?.run(#selector(EditorCanvas.formatMarkdown(_:)), from: sender)
    }

    /// Shows the block that the cursor is in as its code, or as it looks again.
    @objc func editBlockAsCode(_: Any?) {
        editing?.settle()
        if editing?.hasSeveral == true || editing?.preview?.toggleBlockAsCode() != true {
            NSSound.beep()
        }
    }

    @objc func addCursorAbove(_: Any?) {
        editing?.addCursorOnNextLine(isAbove: true)
    }

    @objc func addCursorBelow(_: Any?) {
        editing?.addCursorOnNextLine(isAbove: false)
    }

    @objc func addCursorsToLineEnds(_: Any?) {
        editing?.addCursorsToLineEnds()
    }

    /// What Escape does.
    func cancel() {
        if editing?.hasSeveral == true {
            editing?.keepOnlyMain()
        } else if let finding = editing?.preview?.finding, finding.bar != nil {
            finding.close()
        }
    }

    /// As it's written in the file, marks included.
    override func copy(_: Any?) {
        canvas?.copy(nil)
    }

    override func cut(_: Any?) {
        editing?.settle()
        let place = place
        if editing?.hasSeveral == true {
            canvas?.copy(nil)
            removeBackward()
        } else if selectedRange().length > 0 {
            canvas?.copy(nil)
            attempt { $0.removeInPreview(place) }
        } else if place == .Text || place == .Written {
            editing?.run(#selector(EditorCanvas.cut(_:)))
        } else {
            // With nothing selected, it would be the whole line, and that can be what makes a table one.
            NSSound.beep()
        }
    }

    override func paste(_: Any?) {
        editing?.settle()
        let place = place
        if let editing, editing.hasSeveral, let text = NSPasteboard.general.string(forType: .string) {
            let places = editing.places
            attempt { $0.typeAtEachCursor(std.string(text), places) }
        } else if selectedRange().length == 0, place == .Text {
            editing?.run(#selector(EditorCanvas.paste(_:)))
        } else if let text = NSPasteboard.general.string(forType: .string) {
            attempt { $0.typeInPreview(std.string(text), place) }
        }
    }

    override func pasteAsPlainText(_ sender: Any?) {
        paste(sender)
    }

    override func pasteAsRichText(_ sender: Any?) {
        paste(sender)
    }

    override func delete(_: Any?) {
        removeBackward()
    }
}
#endif
