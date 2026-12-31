#if os(macOS)
import AppKit
import TransomCore

extension EditorWindowController {
    @objc func goToLine(_: Any?) {
        guard let editor = front?.editor, let window else {
            return
        }
        let current = editor.canvas.document.place(of: editor.canvas.textView.primarySelection().head)
        let field = NSTextField(string: "\(current.line + 1):\(current.column + 1)")
        field.frame = NSRect(x: 0, y: 0, width: 160, height: 24)
        let alert = NSAlert()
        alert.messageText = String(localized: "Go to Line")
        alert.informativeText = String(localized: "A line, or a line and column such as 12:5.")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Go"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            let numbers = field.stringValue.split(separator: ":").map { Int64($0.trimmingCharacters(in: .whitespaces)) }
            guard response == .alertFirstButtonReturn, let first = numbers.first, let line = first else {
                return
            }
            let column = numbers.count > 1 ? numbers[1] ?? 1 : 1
            self?.go(to: EditorPosition.Place(line: line - 1, column: column - 1))
        }
    }

    private func go(to place: EditorPosition.Place) {
        front?.go(toStartOf: place)
        front?.focus()
    }
}

extension FileTab {
    func go(toStartOf place: EditorPosition.Place) {
        go(near: place.line) { canvas in
            let offset = canvas.document.offset(of: place)
            canvas.select { $0.setSelection(offset, offset) }
        }
    }
}

extension EditorArea {
    /// Shows a file, at a place in it when there's one.
    @discardableResult
    func open(_ path: String, goingTo place: EditorPosition.Place?) -> FileTab {
        let tab = open(path)
        if let place {
            tab.go(toStartOf: place)
        }
        return tab
    }
}
#endif
