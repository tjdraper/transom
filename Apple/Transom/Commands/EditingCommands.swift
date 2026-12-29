#if os(macOS)
import AppKit

/// The commands about the text that's being edited, with PHPStorm's shortcuts.
extension Command {
    static let lines = [
        Command(
            id: "duplicateLines", title: String(localized: "Duplicate Line or Selection"), place: .edit,
            action: #selector(EditorCanvas.duplicateLines(_:)), shortcut: Shortcut("d"), startsGroup: true
        ),
        Command(
            id: "removeLines", title: String(localized: "Delete Line"), place: .edit,
            action: #selector(EditorCanvas.removeLines(_:)), shortcut: Shortcut("\u{8}")
        ),
        Command(
            id: "moveLinesUp", title: String(localized: "Move Line Up"), place: .edit,
            action: #selector(EditorCanvas.moveLinesUp(_:)), shortcut: Shortcut("\u{F700}", [.option, .shift])
        ),
        Command(
            id: "moveLinesDown", title: String(localized: "Move Line Down"), place: .edit,
            action: #selector(EditorCanvas.moveLinesDown(_:)), shortcut: Shortcut("\u{F701}", [.option, .shift])
        ),
        Command(
            id: "joinLines", title: String(localized: "Join Lines"), place: .edit,
            action: #selector(EditorCanvas.joinLines(_:)), shortcut: Shortcut("j", [.control, .shift])
        ),
        Command(
            id: "splitLine", title: String(localized: "Split Line"), place: .edit,
            action: #selector(EditorCanvas.splitLine(_:)), shortcut: Shortcut("\r")
        ),
        Command(
            id: "startNewLine", title: String(localized: "Start New Line"), place: .edit,
            action: #selector(EditorCanvas.startNewLine(_:)), shortcut: Shortcut("\r", .shift)
        ),
        Command(
            id: "startNewLineAbove", title: String(localized: "Start New Line Above"), place: .edit,
            action: #selector(EditorCanvas.startNewLineAbove(_:)), shortcut: Shortcut("\r", [.command, .option])
        ),
        Command(
            id: "toggleCase", title: String(localized: "Change Case"), place: .edit,
            action: #selector(EditorCanvas.toggleCase(_:)), shortcut: Shortcut("u", [.command, .shift])
        ),
    ]

    static let selection = [
        Command(
            id: "addNextOccurrence", title: String(localized: "Select Next Occurrence"), place: .selection,
            action: #selector(EditorCanvas.addNextOccurrence(_:)), shortcut: Shortcut("g", .control)
        ),
        Command(
            id: "removeLastOccurrence", title: String(localized: "Unselect Last Occurrence"), place: .selection,
            action: #selector(EditorCanvas.removeLastOccurrence(_:)), shortcut: Shortcut("g", [.control, .shift])
        ),
        Command(
            id: "selectAllOccurrences", title: String(localized: "Select All Occurrences"), place: .selection,
            action: #selector(EditorCanvas.selectAllOccurrences(_:)), shortcut: Shortcut("g", [.command, .control])
        ),
        Command(
            id: "addCursorAbove", title: String(localized: "Add Cursor Above"), place: .selection,
            action: #selector(EditorCanvas.addCursorAbove(_:)),
            shortcut: Shortcut("\u{F700}", [.command, .option, .shift]), startsGroup: true
        ),
        Command(
            id: "addCursorBelow", title: String(localized: "Add Cursor Below"), place: .selection,
            action: #selector(EditorCanvas.addCursorBelow(_:)),
            shortcut: Shortcut("\u{F701}", [.command, .option, .shift])
        ),
        Command(
            id: "addCursorsToLineEnds", title: String(localized: "Add Cursors to Line Ends"), place: .selection,
            action: #selector(EditorCanvas.addCursorsToLineEnds(_:)), shortcut: Shortcut("g", [.option, .shift])
        ),
        Command(
            id: "toggleColumnSelection", title: String(localized: "Column Selection"), place: .selection,
            action: #selector(EditorCanvas.toggleColumnSelection(_:)),
            shortcut: Shortcut("8", [.command, .shift]), startsGroup: true
        ),
    ]

    static let code = [
        Command(
            id: "toggleLineComment", title: String(localized: "Comment with Line Comment"), place: .code,
            action: #selector(EditorCanvas.toggleLineComment(_:)), shortcut: Shortcut("/"), contextMenus: [.editor]
        ),
        Command(
            id: "toggleBlockComment", title: String(localized: "Comment with Block Comment"), place: .code,
            action: #selector(EditorCanvas.toggleBlockComment(_:)), shortcut: Shortcut("/", [.command, .option])
        ),
        Command(
            id: "indentLines", title: String(localized: "Indent Lines"), place: .code,
            action: #selector(EditorCanvas.indentLines(_:)), startsGroup: true
        ),
        Command(
            id: "outdentLines", title: String(localized: "Unindent Lines"), place: .code,
            action: #selector(EditorCanvas.outdentLines(_:)), shortcut: Shortcut("\t", .shift)
        ),
        Command(
            id: "autoIndentLines", title: String(localized: "Auto-Indent Lines"), place: .code,
            action: #selector(EditorCanvas.autoIndentLines(_:)), shortcut: Shortcut("i", [.control, .option])
        ),
    ]
}
#endif
