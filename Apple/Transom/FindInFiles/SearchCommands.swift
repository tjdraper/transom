#if os(macOS)
import AppKit

extension EditorWindowController {
    /// The project's search, which only its own window has.
    private var projectSearch: SearchPanel? {
        ProjectWindows.shared.window(of: workspace)?.searchPanel
    }

    /// Whether the keyboard is anywhere in this window's search panel.
    var isInSearch: Bool {
        searchPanel?.hasKeyboard == true
    }

    /// Whether a command about finding in files can run, or nil when it's about something else.
    func canSearch(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(replaceChosen(_:)):
            return projectSearch?.search.canReplace == true
        case #selector(goToNextResult(_:)), #selector(goToPreviousResult(_:)):
            return projectSearch?.hasResults == true
        case #selector(closeSearch(_:)):
            return projectSearch != nil
        case #selector(toggleSearchOption(_:)):
            guard let panel = searchPanel, panel.isSearching,
                  let option = (item.representedObject as? String).flatMap(LastSearch.Option.init) else {
                return nil
            }
            item.state = panel.isOn(option) ? .on : .off
            return SearchSettings.options.contains(option)
        default:
            return nil
        }
    }

    @objc func findInFiles(_: Any?) {
        openSearch(replacing: false)
    }

    @objc func replaceInFiles(_: Any?) {
        openSearch(replacing: true)
    }

    private func openSearch(replacing: Bool) {
        // From the panel's own fields, it's what's typed there that counts.
        let selected = searchPanel?.isSearching == true ? nil : (front?.finding as? EditorFinding)?.selectedText
        ProjectWindows.shared.window(of: workspace)?.openSearch(replacing: replacing, lookingFor: selected)
    }

    @objc func replaceChosen(_: Any?) {
        projectSearch?.search.replaceChosen(over: projectSearch?.window)
    }

    @objc func goToNextResult(_: Any?) {
        projectSearch?.goToNeighbor(1)
    }

    @objc func goToPreviousResult(_: Any?) {
        projectSearch?.goToNeighbor(-1)
    }

    @objc func closeSearch(_: Any?) {
        ProjectWindows.shared.window(of: workspace)?.closeSearch()
    }
}
#endif
