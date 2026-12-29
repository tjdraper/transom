#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Takes the keyboard and mouse for the text.
final class EditorCanvas: NSView, NSMenuItemValidation {
    let file: OpenFile
    /// This editor's own cursors and scroll position.
    let textView: transom.DocumentView
    let surface: EditorSurface
    weak var editor: EditorView?
    private var dragUnit: DragUnit = .character
    private var isPointerHidden = false
    private var dragStart = transom.ByteOffset()

    private enum DragUnit { case character, word, line }

    var document: transom.Document { file.document }

    init(file: OpenFile) {
        self.file = file
        textView = transom.DocumentView.create(file.document)
        surface = EditorSurface(document: file.document, textView: textView, font: EditorFont(size: 13))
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
        surface.theme = EditorTheme(isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        editor?.refresh()
    }

    override func becomeFirstResponder() -> Bool {
        surface.showsCarets = true
        editor?.onFocus?()
        editor?.refresh()
        return true
    }

    override func resignFirstResponder() -> Bool {
        file.commitComposing()
        surface.showsCarets = false
        editor?.refresh()
        return true
    }

    /// Changes the text, and shows it, here and in every other editor that has the file.
    func edit(_ change: (transom.DocumentView) -> Void) {
        file.edit { change(textView) }
        didEdit()
        file.showText(except: editor)
    }

    /// Changes the selection, which also commits what an input method was composing.
    func select(_ change: (transom.DocumentView) -> Void) {
        file.select { change(textView) }
    }

    private func didEdit() {
        editor?.refresh(revealing: textView.primarySelection().head)
        inputContext?.invalidateCharacterCoordinates()
        NSAccessibility.post(element: self, notification: .valueChanged)
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    func didMoveSelection() {
        editor?.refresh(revealing: textView.primarySelection().head)
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    // MARK: Mouse

    override func scrollWheel(with event: NSEvent) { editor?.scrollView.scrollWheel(with: event) }

    override func resetCursorRects() {
        addCursorRect(
            CGRect(x: surface.gutterWidth, y: 0, width: bounds.width - surface.gutterWidth, height: bounds.height),
            cursor: .iBeam)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if inputContext?.handleEvent(event) == true { return }
        let point = convert(event.locationInWindow, from: nil)
        file.commitComposing()
        let offset = surface.offset(at: point)
        dragStart = offset
        if event.modifierFlags.isSuperset(of: [.option, .shift]) {
            textView.addCursor(offset)
        } else if event.modifierFlags.contains(.shift) {
            dragStart = textView.primarySelection().anchor
            textView.setSelection(dragStart, offset)
        } else {
            select(clicks: event.clickCount, at: offset)
        }
        didMoveSelection()
    }

    private func select(clicks: Int, at offset: transom.ByteOffset) {
        switch clicks {
        case 1:
            dragUnit = .character
            textView.setSelection(offset, offset)
        case 2:
            dragUnit = .word
            textView.selectWord(offset)
        default:
            dragUnit = .line
            textView.selectLine(offset)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        extendSelection(to: convert(event.locationInWindow, from: nil))
    }

    private func extendSelection(to point: CGPoint) {
        let offset = surface.offset(at: point)
        guard dragUnit != .character else {
            textView.setSelection(dragStart, offset)
            didMoveSelection()
            return
        }
        let isWord = dragUnit == .word
        func unit(at offset: transom.ByteOffset) -> (transom.ByteOffset, transom.ByteOffset) {
            if isWord {
                textView.selectWord(offset)
            } else {
                textView.selectLine(offset)
            }
            let selection = textView.primarySelection()
            return (selection.anchor, selection.head)
        }
        let start = unit(at: dragStart)
        let end = unit(at: offset)
        if offset < dragStart {
            textView.setSelection(start.1, end.0)
        } else {
            textView.setSelection(start.0, end.1)
        }
        didMoveSelection()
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
        let options: NSTrackingArea.Options = [.mouseMoved, .activeInKeyWindow, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
    }

    override func mouseMoved(with _: NSEvent) { isPointerHidden = false }

    override func keyDown(with event: NSEvent) {
        hidePointer()
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if modifiers == [.command, .option, .shift], let key = event.specialKey, key == .upArrow || key == .downArrow {
            select { $0.addCursorOnNextRow(key == .upArrow) }
            didMoveSelection()
            return
        }
        interpretKeyEvents([event])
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
        } else if let motion = EditorKeys.deletions[selector] {
            remove(motion)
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
        case #selector(cancelOperation):
            select { $0.keepOnlyPrimary() }
            didMoveSelection()
        default: super.doCommand(by: selector)
        }
    }

    // MARK: Menu commands

    override func selectAll(_: Any?) {
        select { $0.selectAll() }
        editor?.refresh()
    }

    @objc func copy(_: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(textView.selectedText()), forType: .string)
    }

    @objc func cut(_ sender: Any?) {
        copy(sender)
        edit { $0.insertText(std.string("")) }
    }

    @objc func paste(_: Any?) {
        guard let string = NSPasteboard.general.string(forType: .string) else { return }
        edit { $0.paste(std.string(string)) }
    }

    @objc func undo(_: Any?) {
        edit { $0.undo() }
    }

    @objc func redo(_: Any?) {
        edit { $0.redo() }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let selection = textView.primarySelection()
        return switch item.action {
        case #selector(copy(_:)): selection.anchor != selection.head
        case #selector(cut(_:)): file.isReady && selection.anchor != selection.head
        case #selector(paste(_:)): file.isReady && NSPasteboard.general.string(forType: .string) != nil
        case #selector(undo(_:)): file.isReady && document.canUndo()
        case #selector(redo(_:)): file.isReady && document.canRedo()
        default: true
        }
    }
}
#endif
