#if os(macOS)
import AppKit
import TransomKit

/// A tab whose file was changed or deleted by something else.
extension FileTab {
    /// Whether its file, open yet or not, has changes that conflict.
    var hasConflict: Bool {
        if let file {
            return !file.status.state.conflicts.isEmpty
        }
        return workspace.unsaved.contains { $0.conflicts > 0 && $0.path.utf8.elementsEqual(path.utf8) }
    }

    /// Whether its file is gone from the disk, while its text is still here.
    var isDeleted: Bool {
        file?.isDeleted == true
    }

    func startComparing() {
        guard comparison == nil, let file, editor != nil else {
            return
        }
        let comparison = ComparisonView(of: file)
        comparison.onChange = { [weak self] in
            guard let self else {
                return
            }
            part?.tabChanged(self)
        }
        comparison.onSettled = { [weak self] in self?.stopComparing() }
        comparison.onFocus = { [weak self] in self?.part?.becomeActive() }
        comparison.onFailure = { [weak self] error in
            guard let self else {
                return
            }
            stopComparing()
            FailureAlert.show(
                String(localized: "The versions can’t be compared right now"), error, on: workspace.runner, over: window
            )
        }
        replaceContent { self.comparison = comparison }
    }

    func stopComparing() {
        if comparison != nil {
            replaceContent { comparison = nil }
        }
    }

    private func replaceContent(_ change: () -> Void) {
        let hadFocus = (window?.firstResponder as? NSView).map { view in
            content.map(view.isDescendant(of:)) ?? false
        } ?? false
        content?.removeFromSuperview()
        change()
        if part?.front === self {
            part?.show(self)
        }
        part?.tabChanged(self)
        if hadFocus {
            focus()
        }
    }
}
#endif
