#if os(macOS)
import AppKit

extension EditorWindowController {
    static let zooming: Set<Selector> = [
        #selector(zoomIn(_:)), #selector(zoomOut(_:)), #selector(showActualSize(_:)), #selector(zoomToFit(_:)),
    ]

    @objc func zoomIn(_: Any?) { front?.zoomable?.zoom(isIn: true) }
    @objc func zoomOut(_: Any?) { front?.zoomable?.zoom(isIn: false) }
    @objc func showActualSize(_: Any?) { front?.zoomable?.showActualSize() }
    @objc func zoomToFit(_: Any?) { front?.zoomable?.zoomToFit() }

    /// Opens a file in the app that macOS has for it, or shows it in Finder when there's none that's safe.
    @objc func openElsewhere(_ sender: Any?) {
        if let tab = ((sender as? NSMenuItem)?.menu as? FileTabMenu)?.tab ?? front {
            OpeningElsewhere(of: tab.path, in: workspace).open(over: window)
        }
    }
}
#endif
