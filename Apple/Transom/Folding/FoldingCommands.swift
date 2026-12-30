#if os(macOS)
import AppKit
import TransomCore

extension EditorCanvas {
    static let foldingCommands: Set<Selector> = [
        #selector(fold(_:)), #selector(unfold(_:)), #selector(foldNested(_:)), #selector(unfoldNested(_:)),
        #selector(foldAll(_:)), #selector(unfoldAll(_:)),
    ]

    @objc func fold(_: Any?) { changeFolds { $0.foldAtCursors(false) } }
    @objc func unfold(_: Any?) { changeFolds { $0.unfoldAtCursors(false) } }
    @objc func foldNested(_: Any?) { changeFolds { $0.foldAtCursors(true) } }
    @objc func unfoldNested(_: Any?) { changeFolds { $0.unfoldAtCursors(true) } }
    @objc func foldAll(_: Any?) { changeFolds { $0.foldAll() } }
    @objc func unfoldAll(_: Any?) { changeFolds { $0.unfoldAll() } }

    /// Folds or opens what a click on an arrow or a placeholder is about. Option does everything inside it too.
    func foldLine(for event: NSEvent, at point: CGPoint) -> Bool {
        guard let line = surface.folds.line(at: point, on: surface) else {
            return false
        }
        select { $0.toggleFold(line, event.modifierFlags.contains(.option)) }
        editor?.refresh()
        return true
    }

    private func changeFolds(_ change: (transom.DocumentView) -> Void) {
        let before = textView.rowCount()
        select(change)
        didMoveSelection()
        let rows = textView.rowCount()
        guard rows != before else {
            NSSound.beep()
            return
        }
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: rows < before ? String(localized: "Folded") : String(localized: "Unfolded")]
        )
    }
}
#endif
