#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// A Markdown preview that takes typing. AppKit draws its text, moves its cursor, and selects in it, and everything
/// that would change the text goes to the file instead.
final class MarkdownEditingView: MarkdownTextView {
    weak var editing: MarkdownEditing?
    /// What's selected besides the main selection, which is AppKit's.
    private(set) lazy var others = MarkdownOtherSelections(in: self)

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
        others.isInUse = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        MainMenu.focusLeft()
        others.isInUse = false
        if canvas?.textView.hasMarkedText() == true {
            unmarkText()
        }
        return super.resignFirstResponder()
    }

    override func settle() {
        super.settle()
        others.refresh()
    }

    override func settleSoon() {
        super.settleSoon()
        others.refresh()
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        others.draw(in: rect)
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
        if event.modifierFlags.intersection([.command, .option, .shift, .control]) == [.option, .shift] {
            window?.makeFirstResponder(self)
            editing?.addSelection(from: event)
            return
        }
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
            // Some of them do something else here.
            if responds(to: command.action) {
                return validateUserInterfaceItem(item) && NSApp.sendAction(command.action, to: self, from: item)
            }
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
            #selector(selectAll(_:)), #selector(formatMarkdown(_:)), #selector(addCursorAbove(_:)),
            #selector(addCursorBelow(_:)), #selector(addCursorsToLineEnds(_:)),
        ]
        if item.action == #selector(editBlockAsCode(_:)) {
            let isOn = place == .Written || editing?.preview?.isBlockAsCode == true
            (item as? NSMenuItem)?.state = isOn ? .on : .off
            return isEditable
        }
        if let item = item as? NSMenuItem, let action = item.action, theCodes.contains(action) {
            return canvas?.validateMenuItem(item) == true
        }
        return super.validateUserInterfaceItem(item)
    }

    /// What AppKit itself does for a key, such as moving the cursor.
    func doAppKits(_ selector: Selector) {
        super.doCommand(by: selector)
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline(_:)): startParagraph()
        case #selector(insertLineBreak(_:)): breakLine()
        case #selector(insertTab(_:)): tab(isBackward: false)
        case #selector(insertBacktab(_:)): tab(isBackward: true)
        case #selector(deleteBackward(_:)): removeBackward()
        case let selector where Self.deletions[selector] != nil:
            Self.deletions[selector].map(remove)
        case #selector(cancelOperation(_:)): cancel()
        default:
            editing?.settle()
            if editing?.hasSeveral == true, NSStringFromSelector(selector).hasPrefix("move") {
                editing?.moveEach(by: selector)
            } else if !movesToHidden(by: selector) {
                super.doCommand(by: selector)
            }
        }
    }
}
#endif
