#if os(iOS)
import CxxStdlib
import TransomCore
import UIKit

/// Takes touches and the keyboard for the text. UIKit's own text interaction draws the caret, the
/// selection handles, and the magnifier over it.
final class TouchTextCanvas: UIView, UIGestureRecognizerDelegate {
    let model: EditorModel
    let surface: EditorSurface
    weak var editor: TouchEditorView?
    weak var inputDelegate: (any UITextInputDelegate)?
    lazy var tokenizer: any UITextInputTokenizer = CodeTokenizer(canvas: self)
    var markedTextStyle: [NSAttributedString.Key: Any]?
    private let interaction = UITextInteraction(for: .editable)

    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .no

    var document: transom.Document { model.document }

    init(model: EditorModel) {
        self.model = model
        surface = EditorSurface(document: model.document, font: EditorFont(size: 13))
        super.init(frame: .zero)
        layer.addSublayer(surface.root)
        surface.root.masksToBounds = true
        surface.drawsPrimarySelection = false
        interaction.textInput = self
        addInteraction(interaction)
        let fold = UITapGestureRecognizer(target: self, action: #selector(tapGutter))
        fold.delegate = self
        addGestureRecognizer(fold)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (view: Self, _) in
            view.updateAppearance()
        }
        inputAccessoryView = KeyRow(canvas: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    override var canBecomeFirstResponder: Bool { true }

    private var accessory: UIView?
    override var inputAccessoryView: UIView? {
        get { accessory }
        set { accessory = newValue }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.root.frame = bounds
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAppearance()
    }

    private func updateAppearance() {
        surface.scale = max(traitCollection.displayScale, 1)
        surface.theme = EditorTheme(isDark: traitCollection.userInterfaceStyle == .dark)
        tintColor = UIColor(cgColor: surface.theme.cursor)
        editor?.backgroundColor = UIColor(cgColor: surface.theme.background)
        editor?.refresh()
    }

    /// UIKit asks for the caret and selection again only when it's told they moved.
    func didScroll() {
        for case let display as UITextSelectionDisplayInteraction in interactions {
            display.setNeedsSelectionUpdate()
        }
    }

    // MARK: Changes that don't come from the keyboard

    func changeText(_ change: () -> Void) {
        inputDelegate?.textWillChange(self)
        inputDelegate?.selectionWillChange(self)
        change()
        didEdit()
        inputDelegate?.selectionDidChange(self)
        inputDelegate?.textDidChange(self)
    }

    func changeSelection(_ change: () -> Void) {
        inputDelegate?.selectionWillChange(self)
        change()
        editor?.refresh(revealing: document.primarySelection().head)
        inputDelegate?.selectionDidChange(self)
    }

    func didEdit() {
        editor?.refresh(revealing: document.primarySelection().head)
        model.parseInBackgroundIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    // MARK: Folding

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        let isInGutter = recognizer.location(in: self).x < surface.gutterWidth
        if recognizer.delegate === self {
            return isInGutter
        }
        return !isInGutter || recognizer is UIPanGestureRecognizer
    }

    @objc private func tapGutter(_ recognizer: UITapGestureRecognizer) {
        if let line = surface.gutterLine(at: recognizer.location(in: self)) {
            document.toggleFold(line)
            editor?.refresh()
        }
    }

    // MARK: Hardware keyboards and the edit menu

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [.command, .alternate, .shift], action: #selector(addCursorAbove)),
            UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [.command, .alternate, .shift], action: #selector(addCursorBelow)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(keepOnlyPrimary)),
            UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoEdit)),
            UIKeyCommand(input: "z", modifierFlags: [.command, .shift], action: #selector(redoEdit)),
        ]
    }

    @objc func addCursorAbove() { changeSelection { document.addCursorOnNextRow(true) } }
    @objc func addCursorBelow() { changeSelection { document.addCursorOnNextRow(false) } }
    @objc func keepOnlyPrimary() { changeSelection { document.keepOnlyPrimary() } }
    @objc func undoEdit() { changeText { document.undo() } }
    @objc func redoEdit() { changeText { document.redo() } }

    func move(_ motion: transom.Motion) { changeSelection { document.move(motion, false) } }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        let selection = document.primarySelection()
        switch action {
        case #selector(copy(_:)), #selector(cut(_:)): return selection.anchor != selection.head
        case #selector(paste(_:)): return UIPasteboard.general.hasStrings
        case #selector(selectAll(_:)): return true
        default: return super.canPerformAction(action, withSender: sender)
        }
    }

    override func copy(_ sender: Any?) { UIPasteboard.general.string = String(document.selectedText()) }

    override func cut(_ sender: Any?) {
        copy(sender)
        changeText { document.insertText(std.string("")) }
    }

    override func paste(_ sender: Any?) {
        guard let string = UIPasteboard.general.string else { return }
        changeText { document.insertText(std.string(string)) }
    }

    override func selectAll(_ sender: Any?) { changeSelection { document.selectAll() } }
}
#endif
