#if os(macOS)
import AppKit
import TransomCore

extension EditorWindowController {
    private var finding: (any Finding)? {
        front?.finding
    }

    private var editorFinding: EditorFinding? {
        finding as? EditorFinding
    }

    /// Whether a command about finding can run, or nil when it's about something else.
    func canFind(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(find(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)):
            return finding != nil
        case #selector(useSelectionForFind(_:)):
            return finding?.canUseSelection == true
        case #selector(replace(_:)):
            return front?.file?.isReady == true && editorFinding != nil
        case #selector(selectMatches(_:)):
            return editorFinding?.bar != nil
        case #selector(replaceNext(_:)), #selector(replaceAll(_:)):
            return editorFinding?.bar != nil && front?.file?.isReady == true
        case #selector(toggleSearchOption(_:)):
            let option = (item.representedObject as? String).flatMap(LastSearch.Option.init)
            item.state = option.map { finding?.isOn($0) == true } == true ? .on : .off
            return finding?.bar != nil && option != .ignored
        default:
            return nil
        }
    }

    @objc func find(_: Any?) { finding?.open(replacing: false) }
    @objc func replace(_: Any?) { editorFinding?.open(replacing: true) }
    @objc func findNext(_: Any?) { finding?.goToNext(isBackward: false) }
    @objc func findPrevious(_: Any?) { finding?.goToNext(isBackward: true) }
    @objc func selectMatches(_: Any?) { editorFinding?.selectAll() }
    @objc func replaceNext(_: Any?) { editorFinding?.replaceNext() }
    @objc func replaceAll(_: Any?) { editorFinding?.replaceAll() }

    @objc func useSelectionForFind(_: Any?) {
        if finding?.useSelection() != true {
            NSSound.beep()
        }
    }

    @objc func toggleSearchOption(_ sender: NSMenuItem) {
        guard let option = (sender.representedObject as? String).flatMap(LastSearch.Option.init) else {
            return
        }
        if let searchPanel, searchPanel.isSearching {
            searchPanel.toggle(option)
        } else {
            finding?.toggle(option)
        }
    }
}
#endif
