#if os(macOS)
import AppKit
import TransomCore

/// Finding and replacing in the file being edited, with PHPStorm's shortcuts.
extension Command {
    static let finding = [
        Command(
            id: "find", title: String(localized: "Find…"), place: .edit,
            action: #selector(EditorWindowController.find(_:)), shortcut: Shortcut("f"), submenu: .find,
            startsGroup: true
        ),
        Command(
            id: "replace", title: String(localized: "Replace…"), place: .edit,
            action: #selector(EditorWindowController.replace(_:)), shortcut: Shortcut("r"), submenu: .find
        ),
        Command(
            id: "findNext", title: String(localized: "Find Next"), place: .edit,
            action: #selector(EditorWindowController.findNext(_:)), shortcut: Shortcut("g"), submenu: .find,
            startsGroup: true
        ),
        Command(
            id: "findPrevious", title: String(localized: "Find Previous"), place: .edit,
            action: #selector(EditorWindowController.findPrevious(_:)), shortcut: Shortcut("g", [.command, .shift]),
            submenu: .find
        ),
        Command(
            id: "useSelectionForFind", title: String(localized: "Use Selection for Find"), place: .edit,
            action: #selector(EditorWindowController.useSelectionForFind(_:)), submenu: .find
        ),
        Command(
            id: "selectMatches", title: String(localized: "Select All Found"), place: .edit,
            action: #selector(EditorWindowController.selectMatches(_:)), submenu: .find
        ),
        Command(
            id: "replaceNext", title: String(localized: "Replace and Find Next"), place: .edit,
            action: #selector(EditorWindowController.replaceNext(_:)), submenu: .find, startsGroup: true
        ),
        Command(
            id: "replaceAll", title: String(localized: "Replace All"), place: .edit,
            action: #selector(EditorWindowController.replaceAll(_:)), submenu: .find
        ),
    ] + LastSearch.Option.allCases.map { option in
        Command(
            id: "searchOption.\(option.rawValue)", title: option.title, place: .edit,
            action: #selector(EditorWindowController.toggleSearchOption(_:)), submenu: .find, value: option.rawValue,
            startsGroup: option == .matchCase
        )
    }
}

private extension LastSearch.Option {
    var title: String {
        switch self {
        case .matchCase: String(localized: "Match Case")
        case .wholeWords: String(localized: "Whole Words")
        case .regex: String(localized: "Regular Expression")
        case .selection: String(localized: "In Selection Only")
        }
    }
}

extension EditorWindowController {
    private var finding: (any Finding)? {
        area.front?.finding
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
            return area.front?.file?.isReady == true && editorFinding != nil
        case #selector(selectMatches(_:)):
            return editorFinding?.bar != nil
        case #selector(replaceNext(_:)), #selector(replaceAll(_:)):
            return editorFinding?.bar != nil && area.front?.file?.isReady == true
        case #selector(toggleSearchOption(_:)):
            let option = (item.representedObject as? String).flatMap(LastSearch.Option.init)
            item.state = option.map { finding?.isOn($0) == true } == true ? .on : .off
            return finding?.bar != nil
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
        if let option = (sender.representedObject as? String).flatMap(LastSearch.Option.init) {
            finding?.toggle(option)
        }
    }
}
#endif
