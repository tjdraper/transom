#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// A Markdown preview that takes typing. AppKit draws its text, moves its cursor, and selects in it, and everything
/// that would change the text goes to the file instead.
final class MarkdownEditingView: MarkdownTextView {
    weak var editing: MarkdownEditing?

    /// The code's commands that go by how code is laid out.
    private static let onlyInCode = EditorCanvas.foldingCommands.union([
        #selector(EditorCanvas.toggleColumnSelection(_:)), #selector(EditorCanvas.goToNextChange(_:)),
        #selector(EditorCanvas.goToPreviousChange(_:)), #selector(EditorCanvas.showOldLines(_:)),
        #selector(EditorCanvas.putBackLines(_:)),
    ])

    override init() {
        super.init()
        isEditable = true
        allowsUndo = false
        importsGraphics = false
        usesFontPanel = false
        usesRuler = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticTextCompletionEnabled = false
        smartInsertDeleteEnabled = false
        inlinePredictionType = .no
        writingToolsBehavior = .none
        menu = MainMenu.contextMenu(of: .editor)
        setAccessibilityLabel(String(localized: "Preview"))
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    var canvas: EditorCanvas? {
        editing?.canvas
    }

    var shownText: NSString {
        string as NSString
    }

    // MARK: What AppKit would do by itself

    override func shouldChangeText(in _: NSRange, replacementString _: String?) -> Bool {
        false
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        []
    }

    override func becomeFirstResponder() -> Bool {
        MainMenu.showShortcuts(in: focus)
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        MainMenu.focusLeft()
        if canvas?.textView.hasMarkedText() == true {
            unmarkText()
        }
        return super.resignFirstResponder()
    }

    // MARK: Selecting

    override func setSelectedRanges(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting, let editing, !editing.isShowing {
            editing.takeSelection()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let place = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
            if place < shownText.length,
               let target = textStorage?.attribute(.markdownLink, at: place, effectiveRange: nil) as? MarkdownTarget {
                onTarget?(target, place)
                return
            }
        }
        editing?.settle()
        super.mouseDown(with: event)
    }

    override func selectAll(_: Any?) {
        editing?.selectAll()
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        guard !hasMarkedText() else {
            super.keyDown(with: event)
            return
        }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .shift, event.specialKey == .carriageReturn {
            breakLine()
        } else if modifiers == .shift, event.specialKey == .backTab {
            doCommand(by: #selector(insertBacktab(_:)))
        } else if !performShortcut(event) {
            NSCursor.setHiddenUntilMouseMoves(true)
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, let shortcut = Settings.shared.shortcuts.shortcut(pressed: event),
           perform(shortcut) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// As in the code, a shortcut never types anything, even when its command can't run here.
    private func performShortcut(_ event: NSEvent) -> Bool {
        guard let shortcut = Settings.shared.shortcuts.shortcut(pressed: event) else {
            return false
        }
        if perform(shortcut) || NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
            return true
        }
        if shortcut.typesText {
            NSSound.beep()
        }
        return shortcut.typesText
    }

    private var focus: Command.Focus {
        canvas.map { .editor($0.document.language()) } ?? .unknown
    }

    private func perform(_ shortcut: Shortcut) -> Bool {
        let shortcuts = Settings.shared.shortcuts
        if let command = shortcuts.command(with: shortcut, in: focus), command.place == .editor,
           !Self.onlyInCode.contains(command.action) {
            let item = command.menuItem(withShortcut: false)
            guard canvas?.validateMenuItem(item) == true else {
                return false
            }
            editing?.run(command.action, from: item)
            return true
        }
        guard let command = shortcuts.command(with: shortcut, in: .viewer), command.place == .viewer else {
            return false
        }
        return NSApp.sendAction(command.action, to: nil, from: command.menuItem(withShortcut: false))
    }

    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let canvas, !Self.onlyInCode.contains(action), canvas.responds(to: action) {
            return canvas
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        let theCodes: Set<Selector> = [
            #selector(undo(_:)), #selector(redo(_:)), #selector(copy(_:)), #selector(cut(_:)), #selector(paste(_:)),
            #selector(selectAll(_:)), #selector(formatMarkdown(_:)),
        ]
        if let item = item as? NSMenuItem, let action = item.action, theCodes.contains(action) {
            return canvas?.validateMenuItem(item) == true
        }
        return super.validateUserInterfaceItem(item)
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline(_:)): startParagraph()
        case #selector(insertLineBreak(_:)): breakLine()
        case #selector(insertTab(_:)): tab(isBackward: false)
        case #selector(insertBacktab(_:)): tab(isBackward: true)
        case #selector(deleteBackward(_:)): removeBackward()
        case #selector(deleteForward(_:)): remove(by: #selector(moveRightAndModifySelection(_:)))
        case let selector where Self.deletions[selector] != nil:
            Self.deletions[selector].map(remove)
        case #selector(cancelOperation(_:)): break
        default:
            editing?.settle()
            if !movesToHidden(by: selector) {
                super.doCommand(by: selector)
            }
        }
    }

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

    /// As it's written in the file, marks included.
    override func copy(_: Any?) {
        canvas?.copy(nil)
    }

    override func cut(_: Any?) {
        editing?.settle()
        let place = place
        if selectedRange().length > 0 {
            canvas?.copy(nil)
            attempt { $0.removeInPreview(place) }
        } else if place == .Text {
            editing?.run(#selector(EditorCanvas.cut(_:)))
        } else {
            // With nothing selected, it would be the whole line, and that can be what makes a table one.
            NSSound.beep()
        }
    }

    override func paste(_: Any?) {
        editing?.settle()
        let place = place
        if place == .Text, selectedRange().length == 0 {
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
