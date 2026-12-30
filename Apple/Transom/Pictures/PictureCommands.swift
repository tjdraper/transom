#if os(macOS)
import AppKit

/// Zooming an image, a PDF, or a preview. Folding has two of these shortcuts in the editor, where there's nothing
/// to zoom.
extension Command {
    static let pictures = [
        Command(
            id: "zoomIn", title: String(localized: "Zoom In"), place: .view,
            action: #selector(EditorWindowController.zoomIn(_:)), shortcut: Shortcut("="), submenu: .picture
        ),
        Command(
            id: "zoomOut", title: String(localized: "Zoom Out"), place: .view,
            action: #selector(EditorWindowController.zoomOut(_:)), shortcut: Shortcut("-"), submenu: .picture
        ),
        Command(
            id: "actualSize", title: String(localized: "Actual Size"), place: .view,
            action: #selector(EditorWindowController.showActualSize(_:)), shortcut: Shortcut("0"), submenu: .picture,
            startsGroup: true
        ),
        Command(
            id: "zoomToFit", title: String(localized: "Zoom to Fit"), place: .view,
            action: #selector(EditorWindowController.zoomToFit(_:)), submenu: .picture
        ),
    ]
}

extension EditorWindowController {
    static let zooming: Set<Selector> = [
        #selector(zoomIn(_:)), #selector(zoomOut(_:)), #selector(showActualSize(_:)), #selector(zoomToFit(_:)),
    ]

    @objc func zoomIn(_: Any?) { area.front?.zoomable?.zoom(isIn: true) }
    @objc func zoomOut(_: Any?) { area.front?.zoomable?.zoom(isIn: false) }
    @objc func showActualSize(_: Any?) { area.front?.zoomable?.showActualSize() }
    @objc func zoomToFit(_: Any?) { area.front?.zoomable?.zoomToFit() }

    /// Opens a file in the app that macOS has for it, or shows it in Finder when there's none that's safe.
    @objc func openElsewhere(_ sender: Any?) {
        if let tab = ((sender as? NSMenuItem)?.menu as? FileTabMenu)?.tab ?? area.front {
            OpeningElsewhere(of: tab.path, in: project).open(over: window)
        }
    }
}
#endif
