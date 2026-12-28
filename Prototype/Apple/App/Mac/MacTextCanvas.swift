#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Takes the keyboard and mouse for the text.
final class MacTextCanvas: NSView, NSUserInterfaceValidations {
    let model: EditorModel
    let surface: EditorSurface
    weak var editor: MacEditorView?
    private var dragUnit: DragUnit = .character
    private var isPointerHidden = false
    private var dragStart = transom.ByteOffset()

    private enum DragUnit { case character, word, line }

    var document: transom.Document { model.document }

    init(model: EditorModel) {
        self.model = model
        surface = EditorSurface(document: model.document, font: EditorFont(size: 13))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(surface.root)
        surface.root.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {}

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.root.frame = CGRect(origin: .zero, size: size)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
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
        editor?.refresh()
        return true
    }

    override func resignFirstResponder() -> Bool {
        document.commitMarkedText()
        surface.showsCarets = false
        editor?.refresh()
        return true
    }

    func didEdit() {
        editor?.refresh(revealing: document.primarySelection().head)
        model.parseInBackgroundIfNeeded()
        inputContext?.invalidateCharacterCoordinates()
        NSAccessibility.post(element: self, notification: .valueChanged)
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    func didMoveSelection() {
        editor?.refresh(revealing: document.primarySelection().head)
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
        document.commitMarkedText()
        let point = convert(event.locationInWindow, from: nil)
        if let line = surface.gutterLine(at: point) {
            document.toggleFold(line)
            editor?.refresh()
            return
        }
        let offset = surface.offset(at: point)
        dragStart = offset
        if event.modifierFlags.isSuperset(of: [.option, .shift]) {
            document.addCursor(offset)
        } else if event.modifierFlags.contains(.shift) {
            dragStart = document.primarySelection().anchor
            document.setSelection(dragStart, offset)
        } else {
            select(clicks: event.clickCount, at: offset)
        }
        didMoveSelection()
    }

    private func select(clicks: Int, at offset: transom.ByteOffset) {
        switch clicks {
        case 1:
            dragUnit = .character
            document.setSelection(offset, offset)
        case 2:
            dragUnit = .word
            document.selectWord(offset)
        default:
            dragUnit = .line
            document.selectLine(offset)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        autoscroll(with: event)
        extendSelection(to: convert(event.locationInWindow, from: nil))
    }

    private func extendSelection(to point: CGPoint) {
        let offset = surface.offset(at: point)
        guard dragUnit != .character else {
            document.setSelection(dragStart, offset)
            didMoveSelection()
            return
        }
        let isWord = dragUnit == .word
        func unit(at offset: transom.ByteOffset) -> (transom.ByteOffset, transom.ByteOffset) {
            isWord ? document.selectWord(offset) : document.selectLine(offset)
            let selection = document.primarySelection()
            return (selection.anchor, selection.head)
        }
        let start = unit(at: dragStart)
        let end = unit(at: offset)
        if offset < dragStart {
            document.setSelection(start.1, end.0)
        } else {
            document.setSelection(start.0, end.1)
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
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { isPointerHidden = false }

    override func keyDown(with event: NSEvent) {
        hidePointer()
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if modifiers == [.command, .option, .shift], let key = event.specialKey, key == .upArrow || key == .downArrow {
            document.addCursorOnNextRow(key == .upArrow)
            didMoveSelection()
            return
        }
        interpretKeyEvents([event])
    }

    func move(_ motion: transom.Motion, extending: Bool = false) {
        document.move(motion, extending)
        didMoveSelection()
    }

    func remove(_ motion: transom.Motion) {
        document.removeInDirection(motion)
        didEdit()
    }

    private var pageRows: Int64 { Int64(max(bounds.height / surface.font.rowHeight - 2, 1)) }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(moveLeft): move(.Left)
        case #selector(moveRight): move(.Right)
        case #selector(moveUp): move(.Up)
        case #selector(moveDown): move(.Down)
        case #selector(moveWordLeft): move(.WordLeft)
        case #selector(moveWordRight): move(.WordRight)
        case #selector(moveToBeginningOfLine), #selector(moveToLeftEndOfLine), #selector(moveToBeginningOfParagraph):
            move(.RowStart)
        case #selector(moveToEndOfLine), #selector(moveToRightEndOfLine), #selector(moveToEndOfParagraph):
            move(.RowEnd)
        case #selector(moveToBeginningOfDocument): move(.DocumentStart)
        case #selector(moveToEndOfDocument): move(.DocumentEnd)
        case #selector(moveLeftAndModifySelection): move(.Left, extending: true)
        case #selector(moveRightAndModifySelection): move(.Right, extending: true)
        case #selector(moveUpAndModifySelection): move(.Up, extending: true)
        case #selector(moveDownAndModifySelection): move(.Down, extending: true)
        case #selector(moveWordLeftAndModifySelection): move(.WordLeft, extending: true)
        case #selector(moveWordRightAndModifySelection): move(.WordRight, extending: true)
        case #selector(moveToBeginningOfLineAndModifySelection), #selector(moveToLeftEndOfLineAndModifySelection):
            move(.RowStart, extending: true)
        case #selector(moveToEndOfLineAndModifySelection), #selector(moveToRightEndOfLineAndModifySelection):
            move(.RowEnd, extending: true)
        case #selector(moveToBeginningOfDocumentAndModifySelection): move(.DocumentStart, extending: true)
        case #selector(moveToEndOfDocumentAndModifySelection): move(.DocumentEnd, extending: true)
        case #selector(pageDown), #selector(scrollPageDown): editor?.scrollRows(Double(pageRows))
        case #selector(pageUp), #selector(scrollPageUp): editor?.scrollRows(-Double(pageRows))
        case #selector(scrollToBeginningOfDocument): editor?.scrollRows(-1e12)
        case #selector(scrollToEndOfDocument): editor?.scrollRows(1e12)
        case #selector(deleteBackward): remove(.Left)
        case #selector(deleteForward): remove(.Right)
        case #selector(deleteWordBackward): remove(.WordLeft)
        case #selector(deleteWordForward): remove(.WordRight)
        case #selector(deleteToBeginningOfLine): remove(.RowStart)
        case #selector(deleteToEndOfLine), #selector(deleteToEndOfParagraph): remove(.RowEnd)
        case #selector(insertNewline(_:)):
            document.insertNewline()
            didEdit()
        case #selector(insertTab):
            document.insertText(std.string("    "))
            didEdit()
        case #selector(cancelOperation):
            document.keepOnlyPrimary()
            didMoveSelection()
        default:
            super.doCommand(by: selector)
        }
    }

    // MARK: Menu commands

    override func selectAll(_ sender: Any?) {
        document.selectAll()
        editor?.refresh()
    }

    @objc func copy(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(document.selectedText()), forType: .string)
    }

    @objc func cut(_ sender: Any?) {
        copy(sender)
        document.insertText(std.string(""))
        didEdit()
    }

    @objc func paste(_ sender: Any?) {
        guard let string = NSPasteboard.general.string(forType: .string) else { return }
        document.insertText(std.string(string))
        didEdit()
    }

    @objc func undo(_ sender: Any?) {
        document.undo()
        didEdit()
    }

    @objc func redo(_ sender: Any?) {
        document.redo()
        didEdit()
    }

    @objc func toggleWrapping(_ sender: Any?) { editor?.isWrapping.toggle() }

    @objc func toggleFold(_ sender: Any?) {
        document.toggleFold(document.lineOf(document.primarySelection().head))
        editor?.refresh()
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        let selection = document.primarySelection()
        switch item.action {
        case #selector(copy(_:)), #selector(cut(_:)): return selection.anchor != selection.head
        case #selector(undo(_:)): return document.canUndo()
        case #selector(redo(_:)): return document.canRedo()
        case #selector(toggleWrapping(_:)):
            (item as? NSMenuItem)?.state = surface.isWrapping ? .on : .off
            return true
        default: return true
        }
    }
}
#endif
