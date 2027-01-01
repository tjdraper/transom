#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// What the commands about the text do, at every cursor.
extension EditorCanvas: NSMenuItemValidation {
    /// Marks what was copied with nothing selected, so that it's pasted as lines of its own.
    private static let wholeLines = NSPasteboard.PasteboardType("transom.whole-lines")

    private static let changingNothing: Set<Selector> = [
        #selector(copy(_:)), #selector(selectAll(_:)), #selector(addNextOccurrence(_:)),
        #selector(removeLastOccurrence(_:)), #selector(selectAllOccurrences(_:)), #selector(addCursorAbove(_:)),
        #selector(addCursorBelow(_:)), #selector(addCursorsToLineEnds(_:)), #selector(toggleColumnSelection(_:)),
        #selector(goToMatchingBracket(_:)),
    ]

    /// For a Markdown file's preview. All of it is code here.
    private static let onlyInPreview: Set<Selector> = [#selector(editBlockAsCode(_:))]

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = item.action else {
            return true
        }
        if let isPossible = canChangeBack(action) {
            return isPossible
        }
        switch action {
        case #selector(toggleColumnSelection(_:)):
            item.state = textView.selectsColumns() ? .on : .off
        case #selector(copy(_:)):
            return !textView.isSelectionMissing()
        case #selector(paste(_:)), #selector(pasteAsIs(_:)):
            return file.isReady && NSPasteboard.general.string(forType: .string) != nil
        case #selector(undo(_:)):
            return file.isReady && (document.canUndo() || file.lastReplacement != nil)
        case #selector(redo(_:)):
            return file.isReady && document.canRedo()
        case #selector(formatMarkdown(_:)):
            return file.isReady && document.isMarkdown
        case let action where Self.foldingCommands.contains(action):
            return file.isReady && !document.language().isPlainText()
        default:
            break
        }
        return !Self.onlyInPreview.contains(action) && (file.isReady || Self.changingNothing.contains(action))
    }

    private func moveCursors(_ change: (transom.DocumentView) -> Void) {
        select(change)
        didMoveSelection()
    }

    // MARK: Undo and the pasteboard

    @objc func redo(_: Any?) { edit { $0.redo() } }

    @objc func copy(_: Any?) {
        guard !textView.isSelectionMissing() else {
            NSSound.beep()
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(String(textView.copiedText()), forType: .string)
        if textView.copiesWholeLines() {
            pasteboard.setData(Data(), forType: Self.wholeLines)
        }
    }

    @objc func cut(_ sender: Any?) {
        copy(sender)
        edit { $0.cut() }
    }

    @objc func paste(_: Any?) {
        guard let string = NSPasteboard.general.string(forType: .string) else { return }
        let isWholeLines = NSPasteboard.general.types?.contains(Self.wholeLines) == true
        edit { $0.paste(std.string(string), isWholeLines) }
    }

    @objc func pasteAsIs(_: Any?) {
        guard let string = NSPasteboard.general.string(forType: .string) else { return }
        edit { $0.pasteAsIs(std.string(string)) }
    }

    // MARK: Lines

    @objc func duplicateLines(_: Any?) { edit { $0.duplicate() } }
    @objc func removeLines(_: Any?) { edit { $0.removeLines() } }
    @objc func moveLinesUp(_: Any?) { edit { $0.moveLines(true) } }
    @objc func moveLinesDown(_: Any?) { edit { $0.moveLines(false) } }
    @objc func joinLines(_: Any?) { edit { $0.joinLines() } }
    @objc func splitLine(_: Any?) { edit { $0.splitLine() } }
    @objc func startNewLine(_: Any?) { edit { $0.startNewLine(false) } }
    @objc func startNewLineAbove(_: Any?) { edit { $0.startNewLine(true) } }
    @objc func toggleCase(_: Any?) { edit { $0.toggleCase() } }

    // MARK: Code

    @objc func toggleLineComment(_: Any?) { edit { $0.toggleLineComment() } }
    @objc func toggleBlockComment(_: Any?) { edit { $0.toggleBlockComment() } }
    @objc func indentLines(_: Any?) { edit { $0.indentLines() } }
    @objc func outdentLines(_: Any?) { edit { $0.outdentLines() } }
    @objc func autoIndentLines(_: Any?) { edit { $0.autoIndentLines() } }

    // MARK: Format

    @objc func formatMarkdown(_ sender: Any?) {
        let value = (sender as? NSMenuItem)?.representedObject as? String
        guard let format = value.flatMap({ MarkdownFormatName(rawValue: $0) })?.format else {
            return
        }
        edit { textView in
            if !textView.formatMarkdown(format) {
                NSSound.beep()
            }
        }
    }

    /// `MarkdownEditingView` does it.
    @objc func editBlockAsCode(_: Any?) {
        NSSound.beep()
    }

    // MARK: Selecting

    override func selectAll(_: Any?) {
        select { $0.selectAll() }
        editor?.refresh()
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    @objc func addNextOccurrence(_: Any?) {
        moveCursors { textView in
            if !textView.addNextOccurrence() {
                NSSound.beep()
            }
        }
    }

    @objc func removeLastOccurrence(_: Any?) { moveCursors { $0.removeLastOccurrence() } }

    @objc func selectAllOccurrences(_: Any?) {
        select { $0.selectAllOccurrences() }
        editor?.refresh()
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    @objc func addCursorAbove(_: Any?) { moveCursors { $0.addCursorOnNextRow(true) } }
    @objc func addCursorBelow(_: Any?) { moveCursors { $0.addCursorOnNextRow(false) } }
    @objc func addCursorsToLineEnds(_: Any?) { moveCursors { $0.addCursorsToLineEnds() } }

    @objc func toggleColumnSelection(_: Any?) {
        moveCursors { $0.setSelectsColumns(!$0.selectsColumns()) }
    }

    @objc func goToMatchingBracket(_: Any?) { moveCursors { $0.moveToMatchingBracket(false) } }
}
#endif
