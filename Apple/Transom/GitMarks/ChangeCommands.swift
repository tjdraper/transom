#if os(macOS)
import AppKit
import TransomCore

/// The commands about what's changed since the last commit, with PHPStorm's shortcuts.
extension Command {
    static let changes = [
        Command(
            id: "nextChange", title: String(localized: "Go to Next Change"), place: .navigate,
            action: #selector(EditorCanvas.goToNextChange(_:)),
            shortcut: Shortcut("\u{F701}", [.control, .option, .shift]), startsGroup: true
        ),
        Command(
            id: "previousChange", title: String(localized: "Go to Previous Change"), place: .navigate,
            action: #selector(EditorCanvas.goToPreviousChange(_:)),
            shortcut: Shortcut("\u{F700}", [.control, .option, .shift])
        ),
        Command(
            id: "showOldLines", title: String(localized: "Show Lines from Last Commit"), place: .navigate,
            action: #selector(EditorCanvas.showOldLines(_:))
        ),
        Command(
            id: "putBackLines", title: String(localized: "Put Back Lines from Last Commit"), place: .code,
            action: #selector(EditorCanvas.putBackLines(_:)), shortcut: Shortcut("z", [.command, .option]),
            startsGroup: true
        ),
    ]
}

extension EditorCanvas {
    /// Whether a command about changes can run, or nil when it's about something else.
    func canChangeBack(_ action: Selector) -> Bool? {
        switch action {
        case #selector(goToNextChange(_:)), #selector(goToPreviousChange(_:)):
            document.lineChangeCount() > 0
        case #selector(showOldLines(_:)):
            !textView.lineChangesAtCursors().isEmpty
        case #selector(putBackLines(_:)):
            file.isReady && (oldLines?.isShown == true || !textView.lineChangesAtCursors().isEmpty)
        default:
            nil
        }
    }

    @objc func goToNextChange(_: Any?) { goToChange(isBackward: false) }
    @objc func goToPreviousChange(_: Any?) { goToChange(isBackward: true) }

    /// Goes on showing the old lines when it was already.
    private func goToChange(isBackward: Bool) {
        let isShowing = oldLines?.isShown == true
        if isShowing, let change = oldLines?.change {
            let start = document.startOf(document.markedLine(change))
            select { $0.setSelection(start, start) }
        }
        var step = transom.SearchStep.NoneFound
        select { step = $0.goToLineChange(isBackward) }
        guard step != .NoneFound else {
            NSSound.beep()
            return
        }
        didMoveSelection(isFarAway: true)
        if isShowing {
            showOldLines(nil)
        } else if let index = textView.lineChangesAtCursors().first {
            NSAccessibility.post(
                element: self, notification: .announcementRequested,
                userInfo: [.announcement: document.lineChange(index).title]
            )
        }
    }

    @objc func showOldLines(_: Any?) {
        guard let index = textView.lineChangesAtCursors().first else {
            NSSound.beep()
            return
        }
        let change = document.lineChange(index)
        if surface.changes.mark(of: change) == nil {
            editor?.refresh(revealing: document.startOf(document.markedLine(change)), isFarAway: true)
        }
        if let mark = surface.changes.mark(of: change) {
            showOldLines(of: mark)
        }
    }

    /// Shows them for a click on a mark.
    func showOldLines(at point: CGPoint) -> Bool {
        guard let mark = surface.changes.mark(at: point) else {
            return false
        }
        showOldLines(of: mark)
        return true
    }

    private func showOldLines(of mark: ChangeMarks.Placed) {
        oldLines?.close()
        let popover = OldLinesPopover(mark.change, in: self)
        oldLines = popover
        let shown = mark.rect.intersection(bounds)
        popover.show(relativeTo: shown.isNull ? mark.rect : shown, of: self, preferredEdge: .maxY)
    }

    /// The change that's shown, or those at the cursors.
    @objc func putBackLines(_: Any?) {
        let shown = oldLines?.isShown == true ? oldLines?.change : nil
        oldLines?.close()
        var isDone = false
        edit(isStayingPut: shown != nil) { textView in
            isDone = shown.map { textView.putBack($0) } ?? textView.putBackAtCursors()
        }
        if !isDone {
            NSSound.beep()
        }
    }

    /// Closes the old lines when the change they were about is another one now.
    func closeOldLinesIfStale() {
        if let oldLines, !oldLines.isCurrent(in: document) {
            oldLines.close()
            self.oldLines = nil
        }
    }
}
#endif
