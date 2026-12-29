#if os(macOS)
import AppKit
import TransomCore

/// What the system's text keys do, by the names it gives them.
enum EditorKeys {
    static let motions: [Selector: (motion: transom.Motion, isExtending: Bool)] = [
        #selector(NSResponder.moveLeft(_:)): (.Left, false),
        #selector(NSResponder.moveRight(_:)): (.Right, false),
        #selector(NSResponder.moveUp(_:)): (.Up, false),
        #selector(NSResponder.moveDown(_:)): (.Down, false),
        #selector(NSResponder.moveWordLeft(_:)): (.WordLeft, false),
        #selector(NSResponder.moveWordRight(_:)): (.WordRight, false),
        #selector(NSResponder.moveToBeginningOfLine(_:)): (.RowStart, false),
        #selector(NSResponder.moveToLeftEndOfLine(_:)): (.RowStart, false),
        #selector(NSResponder.moveToBeginningOfParagraph(_:)): (.RowStart, false),
        #selector(NSResponder.moveToEndOfLine(_:)): (.RowEnd, false),
        #selector(NSResponder.moveToRightEndOfLine(_:)): (.RowEnd, false),
        #selector(NSResponder.moveToEndOfParagraph(_:)): (.RowEnd, false),
        #selector(NSResponder.moveToBeginningOfDocument(_:)): (.DocumentStart, false),
        #selector(NSResponder.moveToEndOfDocument(_:)): (.DocumentEnd, false),
        #selector(NSResponder.moveLeftAndModifySelection(_:)): (.Left, true),
        #selector(NSResponder.moveRightAndModifySelection(_:)): (.Right, true),
        #selector(NSResponder.moveUpAndModifySelection(_:)): (.Up, true),
        #selector(NSResponder.moveDownAndModifySelection(_:)): (.Down, true),
        #selector(NSResponder.moveWordLeftAndModifySelection(_:)): (.WordLeft, true),
        #selector(NSResponder.moveWordRightAndModifySelection(_:)): (.WordRight, true),
        #selector(NSResponder.moveToBeginningOfLineAndModifySelection(_:)): (.RowStart, true),
        #selector(NSResponder.moveToLeftEndOfLineAndModifySelection(_:)): (.RowStart, true),
        #selector(NSResponder.moveToEndOfLineAndModifySelection(_:)): (.RowEnd, true),
        #selector(NSResponder.moveToRightEndOfLineAndModifySelection(_:)): (.RowEnd, true),
        #selector(NSResponder.moveToBeginningOfDocumentAndModifySelection(_:)): (.DocumentStart, true),
        #selector(NSResponder.moveToEndOfDocumentAndModifySelection(_:)): (.DocumentEnd, true),
    ]

    static let pages: [Selector: Int64] = [
        #selector(NSResponder.pageUpAndModifySelection(_:)): -1,
        #selector(NSResponder.pageDownAndModifySelection(_:)): 1,
    ]

    static let deletions: [Selector: transom.Motion] = [
        #selector(NSResponder.deleteBackwardByDecomposingPreviousCharacter(_:)): .Left,
        #selector(NSResponder.deleteForward(_:)): .Right,
        #selector(NSResponder.deleteWordBackward(_:)): .WordLeft,
        #selector(NSResponder.deleteWordForward(_:)): .WordRight,
        #selector(NSResponder.deleteToBeginningOfLine(_:)): .RowStart,
        #selector(NSResponder.deleteToBeginningOfParagraph(_:)): .RowStart,
        #selector(NSResponder.deleteToEndOfLine(_:)): .RowEnd,
        #selector(NSResponder.deleteToEndOfParagraph(_:)): .RowEnd,
    ]
}

/// The shortcuts of the commands that act on the text.
enum EditorShortcuts {
    private static let commands = Command.all.filter { $0.shortcut != nil && belongsToEditor($0) }

    /// Those whose shortcut does something else outside the editor, and what that is.
    static let shared = Command.all.filter { command in
        Command.all.contains { $0.id != command.id && $0.shortcut != nil && $0.shortcut == command.shortcut }
    }

    static func belongsToEditor(_ command: Command) -> Bool {
        EditorCanvas.instancesRespond(to: command.action)
    }

    static func command(for event: NSEvent) -> Command? {
        commands.first { $0.shortcut?.matches(event) == true }
    }

    static func isShared(_ event: NSEvent) -> Bool {
        shared.contains { $0.shortcut?.matches(event) == true }
    }
}
#endif
