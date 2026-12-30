#if os(macOS)
import AppKit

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
