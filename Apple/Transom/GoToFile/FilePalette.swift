#if os(macOS)
import AppKit
import SwiftUI

/// Opens a file by its name, in the window it was opened over.
final class FilePalette {
    static let shared = FilePalette()

    private let panel = PalettePanel(title: String(localized: "Go to File"))
    private var finder: FileFinder?

    /// Closes it when it's open for the same.
    func toggle(_ kind: FileFinder.Kind, over controller: EditorWindowController) {
        let isSame = panel.isOpen && finder?.kind == kind
        close()
        if !isSame {
            show(kind, over: controller)
        }
    }

    private func show(_ kind: FileFinder.Kind, over controller: EditorWindowController) {
        let open: (String, EditorPosition.Place?) -> Void = { [weak self, weak controller] path, place in
            self?.close()
            controller?.area.open(path, goingTo: place)
        }
        guard let project = controller.workspace.openProject else {
            return
        }
        let finder = FileFinder(kind, in: project, over: controller.area.front?.path, open: open)
        self.finder = finder
        let view = FilePaletteView(finder: finder) { [weak self] in
            self?.close()
        }
        panel.show(NSHostingController(rootView: view), commands: FilePaletteCommands(finder))
    }

    private func close() {
        finder?.stop()
        finder = nil
        panel.close()
    }
}

/// What the menu's commands do while the panel is open.
private final class FilePaletteCommands: NSResponder, NSMenuItemValidation {
    private let finder: FileFinder

    init(_ finder: FileFinder) {
        self.finder = finder
        super.init()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    @objc func toggleSearchOption(_: Any?) {
        finder.includesIgnored.toggle()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let isIgnored = item.representedObject as? String == LastSearch.Option.ignored.rawValue
        item.state = isIgnored && finder.includesIgnored ? .on : .off
        return isIgnored && finder.kind == .any
    }
}

extension EditorWindowController {
    @objc func goToFile(_: Any?) {
        FilePalette.shared.toggle(.any, over: self)
    }

    @objc func showRecentFiles(_: Any?) {
        FilePalette.shared.toggle(.recent, over: self)
    }
}
#endif
