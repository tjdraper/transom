#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Takes the keyboard and mouse for the text.
final class EditorCanvas: NSView {
    let file: OpenFile
    /// This editor's own cursors and scroll position.
    let textView: transom.DocumentView
    let surface: EditorSurface
    weak var editor: EditorView?
    let selecting = MouseSelection()
    var oldLines: OldLinesPopover?
    private var isPointerHidden = false

    // Code isn't prose, so the system corrects, completes, and restyles none of it.
    var autocorrectionType = NSTextInputTraitType.no
    var spellCheckingType = NSTextInputTraitType.no
    var grammarCheckingType = NSTextInputTraitType.no
    var smartQuotesType = NSTextInputTraitType.no
    var smartDashesType = NSTextInputTraitType.no
    var smartInsertDeleteType = NSTextInputTraitType.no
    var textReplacementType = NSTextInputTraitType.no
    var dataDetectionType = NSTextInputTraitType.no
    var linkDetectionType = NSTextInputTraitType.no
    var textCompletionType = NSTextInputTraitType.no
    var inlinePredictionType = NSTextInputTraitType.no
    var mathExpressionCompletionType = NSTextInputTraitType.no
    var writingToolsBehavior = NSWritingToolsBehavior.none

    var document: transom.Document { file.document }

    init(file: OpenFile) {
        self.file = file
        textView = transom.DocumentView.create(file.document)
        surface = EditorSurface(document: file.document, textView: textView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(surface.root)
        surface.root.masksToBounds = true
        surface.showsCarets = false
        menu = MainMenu.contextMenu(of: .editor)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("Not used from a nib") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // The surface draws into layers of its own.
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.root.frame = CGRect(origin: .zero, size: size)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Leaving a window, as when its splits change, takes the keyboard without saying so.
        if window == nil, surface.showsCarets {
            MainMenu.focusLeft()
        }
        surface.showsCarets = window?.firstResponder === self
        updateAppearance()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        surface.scale = window?.backingScaleFactor ?? 2
        surface.theme = .current(for: self)
        editor?.refresh()
    }

    override func becomeFirstResponder() -> Bool {
        MainMenu.showShortcuts(in: focus)
        surface.showsCarets = true
        editor?.onFocus?()
        editor?.refresh()
        return true
    }

    override func resignFirstResponder() -> Bool {
        MainMenu.focusLeft()
        file.commitComposing()
        surface.showsCarets = false
        editor?.refresh()
        return true
    }

    /// Changes the text, and shows it, here and in every other editor that has the file.
    func edit(isStayingPut: Bool = false, _ change: (transom.DocumentView) -> Void) {
        file.edit { change(textView) }
        didEdit(isStayingPut: isStayingPut)
        file.showText(except: editor)
    }

    /// Changes the selection, which also commits what an input method was composing.
    func select(_ change: (transom.DocumentView) -> Void) {
        file.select { change(textView) }
    }

    private func didEdit(isStayingPut: Bool) {
        editor?.refresh(revealing: isStayingPut ? nil : textView.primarySelection().head)
        inputContext?.invalidateCharacterCoordinates()
        NSAccessibility.post(element: self, notification: .valueChanged)
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    /// `isFarAway` is for a jump, which shows what's around the place too.
    func didMoveSelection(isFarAway: Bool = false) {
        editor?.refresh(revealing: textView.primarySelection().head, isFarAway: isFarAway)
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    // MARK: Keyboard

    /// Each call waits on the window server for several milliseconds, so it's made once, not for every key.
    private func hidePointer() {
        guard !isPointerHidden else { return }
        isPointerHidden = true
        // After this key is on screen, so the first one isn't slow either.
        Task { NSCursor.setHiddenUntilMouseMoves(true) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        let options: NSTrackingArea.Options = [
            .mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect,
        ]
        addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        isPointerHidden = false
        pointAtGutter(convert(event.locationInWindow, from: nil).x < surface.gutterWidth)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseExited(with _: NSEvent) { pointAtGutter(false) }

    private func pointAtGutter(_ isPointedAt: Bool) {
        if surface.folds.isPointedAt != isPointedAt {
            surface.folds.isPointedAt = isPointedAt
            surface.changes.isPointedAt = isPointedAt
            editor?.refresh()
        }
    }

    override func keyDown(with event: NSEvent) {
        hidePointer()
        // Before the text system, which has its own idea of keys such as ⌥⇧↑. What's being composed comes
        // first, since an input method uses some of them too.
        if hasMarkedText() || !performShortcut(event) {
            interpretKeyEvents([event])
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // The menu would give a shortcut that the file tree has too to the tree.
        let shortcuts = Settings.shared.shortcuts
        if window?.firstResponder === self, let shortcut = shortcuts.shortcut(pressed: event),
           shortcuts.commands(with: shortcut).count > 1, perform(shortcuts.command(with: shortcut, in: focus)) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// A shortcut never types anything, such as the ® of ⌥R, even when its command can't run here.
    private func performShortcut(_ event: NSEvent) -> Bool {
        let shortcuts = Settings.shared.shortcuts
        guard let shortcut = shortcuts.shortcut(pressed: event) else {
            return false
        }
        if perform(shortcuts.command(with: shortcut, in: focus)) {
            return true
        }
        if NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
            return true
        }
        if shortcut.typesText {
            NSSound.beep()
        }
        return shortcut.typesText
    }

    private var focus: Command.Focus {
        .editor(document.language())
    }

    private func perform(_ command: Command?) -> Bool {
        guard let command, command.place == .editor else {
            return false
        }
        let item = command.menuItem(withShortcut: false)
        return validateMenuItem(item) && NSApp.sendAction(command.action, to: self, from: item)
    }

    func move(_ motion: transom.Motion, extending: Bool = false) {
        select { $0.move(motion, extending) }
        didMoveSelection()
    }

    func remove(_ motion: transom.Motion) {
        edit { $0.removeInDirection(motion) }
    }

    private var pageRows: Int64 { Int64(max(bounds.height / surface.font.rowHeight - 2, 1)) }

    override func doCommand(by selector: Selector) {
        if let motion = EditorKeys.motions[selector] {
            move(motion.motion, extending: motion.isExtending)
        } else if selector == #selector(deleteBackward(_:)) {
            edit { $0.removeBackward() }
        } else if let motion = EditorKeys.deletions[selector] {
            remove(motion)
        } else if let direction = EditorKeys.pages[selector] {
            select { $0.moveByRows(direction * pageRows, true) }
            didMoveSelection()
        } else {
            doOtherCommand(by: selector)
        }
    }

    private func doOtherCommand(by selector: Selector) {
        switch selector {
        case #selector(pageDown), #selector(scrollPageDown): editor?.scrollRows(Double(pageRows))
        case #selector(pageUp), #selector(scrollPageUp): editor?.scrollRows(-Double(pageRows))
        case #selector(scrollToBeginningOfDocument): editor?.scrollRows(-1e12)
        case #selector(scrollToEndOfDocument): editor?.scrollRows(1e12)
        case #selector(insertNewline(_:)): edit { $0.insertNewline() }
        case #selector(insertTab): edit { $0.insertIndent() }
        case #selector(insertBacktab): edit { $0.outdentLines() }
        case #selector(cancelOperation):
            guard textView.selectionCount() > 1 || editor?.finding.bar == nil else {
                editor?.finding.close()
                return
            }
            select { $0.keepOnlyPrimary() }
            didMoveSelection()
        default: super.doCommand(by: selector)
        }
    }
}
#endif
