#if os(macOS)
import AppKit

/// What each command in the list does here.
enum CommandActions {
    /// Commands such as `fileTab.1` and `fileTab.2` share the action of `fileTab`.
    static func action(of id: String) -> Selector? {
        all[id.split(separator: ".").first.map(String.init) ?? id]
    }

    private static let all = [app, file, conflict, edit, selection, view, navigate, code, format, window]
        .reduce(into: [:]) { $0.merge($1) { first, _ in first } }

    private static let app: [String: Selector] = [
        "about": #selector(AppDelegate.showAbout(_:)),
        "checkForUpdates": #selector(AppDelegate.checkForUpdates(_:)),
        "showSettings": #selector(AppDelegate.showSettings(_:)),
        "showSettingsFolder": #selector(AppDelegate.showSettingsFolder(_:)),
        "installCommandLineTool": #selector(AppDelegate.installCommandLineTool(_:)),
        "hide": #selector(NSApplication.hide(_:)),
        "hideOthers": #selector(NSApplication.hideOtherApplications(_:)),
        "showAll": #selector(NSApplication.unhideAllApplications(_:)),
        "quit": #selector(NSApplication.terminate(_:)),
    ]

    private static let file: [String: Selector] = [
        "newFile": #selector(FileTreePane.newFile(_:)),
        "newFolder": #selector(FileTreePane.newFolder(_:)),
        "newScratchFile": #selector(EditorWindowController.newScratchFile(_:)),
        "deleteScratchFile": #selector(EditorWindowController.deleteScratchFile(_:)),
        "openFolder": #selector(AppDelegate.openFolder(_:)),
        "showProjects": #selector(AppDelegate.showProjects(_:)),
        "openProjectInTab": #selector(AppDelegate.openProjectInTab(_:)),
        "openProjectInWindow": #selector(AppDelegate.openProjectInWindow(_:)),
        "openProjectOfFile": #selector(EditorWindowController.openProjectOfFile(_:)),
        "openChosen": #selector(FileTreePane.openChosen(_:)),
        "save": #selector(EditorWindowController.save(_:)),
        "saveAs": #selector(EditorWindowController.saveAs(_:)),
        "saveAll": #selector(EditorWindowController.saveAll(_:)),
        "closeTab": #selector(EditorWindowController.closeTab(_:)),
        "closeOtherTabs": #selector(EditorWindowController.closeOtherTabs(_:)),
        "closeTabsToRight": #selector(EditorWindowController.closeTabsToRight(_:)),
        "reopenClosedTab": #selector(EditorWindowController.reopenClosedTab(_:)),
        "closeWindow": #selector(AppDelegate.closeWindow(_:)),
        "closeProject": #selector(EditorWindowController.closeProject(_:)),
        "renameFile": #selector(FileTreePane.renameFile(_:)),
        "duplicateFile": #selector(FileTreePane.duplicateFile(_:)),
        "moveToTrash": #selector(FileTreePane.moveToTrash(_:)),
        "showInFinder": #selector(FileTreePane.showInFinder(_:)),
        "openElsewhere": #selector(EditorWindowController.openElsewhere(_:)),
        "saveCopy": #selector(FileTreePane.saveCopy(_:)),
        "copyPath": #selector(FileTreePane.copyPath(_:)),
        "copyRelativePath": #selector(FileTreePane.copyRelativePath(_:)),
        "language": #selector(EditorWindowController.setLanguage(_:)),
        "indentation": #selector(EditorWindowController.setIndentation(_:)),
        "lineEndings": #selector(EditorWindowController.convertLineEndings(_:)),
        "encoding": #selector(EditorWindowController.setEncoding(_:)),
        "rereadAs": #selector(EditorWindowController.readAgain(_:)),
    ]

    private static let conflict: [String: Selector] = [
        "compareVersions": #selector(EditorWindowController.compareVersions(_:)),
        "keepMine": #selector(EditorWindowController.keepMine(_:)),
        "useTheirs": #selector(EditorWindowController.useTheirs(_:)),
        "chooseMine": #selector(EditorWindowController.chooseMine(_:)),
        "chooseTheirs": #selector(EditorWindowController.chooseTheirs(_:)),
        "chooseBoth": #selector(EditorWindowController.chooseBoth(_:)),
        "finishComparing": #selector(EditorWindowController.finishComparing(_:)),
    ]

    private static let edit: [String: Selector] = [
        "undo": Selector(("undo:")),
        "redo": Selector(("redo:")),
        "cut": #selector(NSText.cut(_:)),
        "copy": #selector(NSText.copy(_:)),
        "paste": #selector(NSText.paste(_:)),
        "pasteAsIs": #selector(EditorCanvas.pasteAsIs(_:)),
        "selectAll": #selector(NSResponder.selectAll(_:)),
        "find": #selector(EditorWindowController.find(_:)),
        "replace": #selector(EditorWindowController.replace(_:)),
        "findNext": #selector(EditorWindowController.findNext(_:)),
        "findPrevious": #selector(EditorWindowController.findPrevious(_:)),
        "useSelectionForFind": #selector(EditorWindowController.useSelectionForFind(_:)),
        "selectMatches": #selector(EditorWindowController.selectMatches(_:)),
        "replaceNext": #selector(EditorWindowController.replaceNext(_:)),
        "replaceAll": #selector(EditorWindowController.replaceAll(_:)),
        "findInFiles": #selector(EditorWindowController.findInFiles(_:)),
        "replaceInFiles": #selector(EditorWindowController.replaceInFiles(_:)),
        "replaceChosen": #selector(EditorWindowController.replaceChosen(_:)),
        "closeSearch": #selector(EditorWindowController.closeSearch(_:)),
        "searchOption": #selector(EditorWindowController.toggleSearchOption(_:)),
        "duplicateLines": #selector(EditorCanvas.duplicateLines(_:)),
        "removeLines": #selector(EditorCanvas.removeLines(_:)),
        "moveLinesUp": #selector(EditorCanvas.moveLinesUp(_:)),
        "moveLinesDown": #selector(EditorCanvas.moveLinesDown(_:)),
        "joinLines": #selector(EditorCanvas.joinLines(_:)),
        "splitLine": #selector(EditorCanvas.splitLine(_:)),
        "startNewLine": #selector(EditorCanvas.startNewLine(_:)),
        "startNewLineAbove": #selector(EditorCanvas.startNewLineAbove(_:)),
        "toggleCase": #selector(EditorCanvas.toggleCase(_:)),
    ]

    private static let selection: [String: Selector] = [
        "addNextOccurrence": #selector(EditorCanvas.addNextOccurrence(_:)),
        "removeLastOccurrence": #selector(EditorCanvas.removeLastOccurrence(_:)),
        "selectAllOccurrences": #selector(EditorCanvas.selectAllOccurrences(_:)),
        "addCursorAbove": #selector(EditorCanvas.addCursorAbove(_:)),
        "addCursorBelow": #selector(EditorCanvas.addCursorBelow(_:)),
        "addCursorsToLineEnds": #selector(EditorCanvas.addCursorsToLineEnds(_:)),
        "toggleColumnSelection": #selector(EditorCanvas.toggleColumnSelection(_:)),
    ]

    private static let view: [String: Selector] = [
        "showPalette": #selector(AppDelegate.showPalette(_:)),
        "toggleFileTree": #selector(ProjectWindowController.toggleFileTree(_:)),
        "focusFileTree": #selector(EditorWindowController.focusFileTree(_:)),
        "revealOpenFile": #selector(EditorWindowController.revealOpenFile(_:)),
        "followOpenFile": #selector(AppDelegate.toggleFollowingOpenFile(_:)),
        "toggleProjectTabBar": #selector(NSWindow.toggleTabBar(_:)),
        "showAllProjectTabs": #selector(NSWindow.toggleTabOverview(_:)),
        "display": #selector(AppDelegate.toggleDisplay(_:)),
        "invisibles": #selector(AppDelegate.showInvisibles(_:)),
        "largerText": #selector(AppDelegate.makeTextLarger(_:)),
        "smallerText": #selector(AppDelegate.makeTextSmaller(_:)),
        "moreLineSpacing": #selector(AppDelegate.addLineSpacing(_:)),
        "lessLineSpacing": #selector(AppDelegate.removeLineSpacing(_:)),
        "ligatures": #selector(AppDelegate.toggleLigatures(_:)),
        "show": #selector(EditorWindowController.showPreview(_:)),
        "zoomIn": #selector(EditorWindowController.zoomIn(_:)),
        "zoomOut": #selector(EditorWindowController.zoomOut(_:)),
        "actualSize": #selector(EditorWindowController.showActualSize(_:)),
        "zoomToFit": #selector(EditorWindowController.zoomToFit(_:)),
    ]

    private static let navigate: [String: Selector] = [
        "goToFile": #selector(EditorWindowController.goToFile(_:)),
        "recentFiles": #selector(EditorWindowController.showRecentFiles(_:)),
        "nextResult": #selector(EditorWindowController.goToNextResult(_:)),
        "previousResult": #selector(EditorWindowController.goToPreviousResult(_:)),
        "goToLine": #selector(EditorWindowController.goToLine(_:)),
        "goToMatchingBracket": #selector(EditorCanvas.goToMatchingBracket(_:)),
        "goToBreadcrumbs": #selector(EditorWindowController.goToBreadcrumbs(_:)),
        "nextChange": #selector(EditorCanvas.goToNextChange(_:)),
        "previousChange": #selector(EditorCanvas.goToPreviousChange(_:)),
        "showOldLines": #selector(EditorCanvas.showOldLines(_:)),
    ]

    private static let code: [String: Selector] = [
        "toggleLineComment": #selector(EditorCanvas.toggleLineComment(_:)),
        "toggleBlockComment": #selector(EditorCanvas.toggleBlockComment(_:)),
        "indentLines": #selector(EditorCanvas.indentLines(_:)),
        "outdentLines": #selector(EditorCanvas.outdentLines(_:)),
        "autoIndentLines": #selector(EditorCanvas.autoIndentLines(_:)),
        "putBackLines": #selector(EditorCanvas.putBackLines(_:)),
        "fold": #selector(EditorCanvas.fold(_:)),
        "unfold": #selector(EditorCanvas.unfold(_:)),
        "foldNested": #selector(EditorCanvas.foldNested(_:)),
        "unfoldNested": #selector(EditorCanvas.unfoldNested(_:)),
        "foldAll": #selector(EditorCanvas.foldAll(_:)),
        "unfoldAll": #selector(EditorCanvas.unfoldAll(_:)),
    ]

    private static let format: [String: Selector] = [
        "format": #selector(EditorCanvas.formatMarkdown(_:)),
        "editBlockAsCode": #selector(EditorCanvas.editBlockAsCode(_:)),
    ]

    private static let window: [String: Selector] = [
        "minimize": #selector(NSWindow.performMiniaturize(_:)),
        "zoom": #selector(NSWindow.performZoom(_:)),
        "nextFileTab": #selector(EditorWindowController.showNextTab(_:)),
        "previousFileTab": #selector(EditorWindowController.showPreviousTab(_:)),
        "fileTab": #selector(EditorWindowController.showTabByNumber(_:)),
        "pinTab": #selector(EditorWindowController.togglePin(_:)),
        "splitRight": #selector(EditorWindowController.splitRight(_:)),
        "splitDown": #selector(EditorWindowController.splitDown(_:)),
        "moveTabToNewWindow": #selector(EditorWindowController.moveTabToFileWindow(_:)),
        "nextEditor": #selector(EditorWindowController.showNextEditor(_:)),
        "previousEditor": #selector(EditorWindowController.showPreviousEditor(_:)),
        "nextProjectTab": #selector(NSWindow.selectNextTab(_:)),
        "previousProjectTab": #selector(NSWindow.selectPreviousTab(_:)),
        "moveProjectToNewWindow": #selector(NSWindow.moveTabToNewWindow(_:)),
        "mergeProjectWindows": #selector(NSWindow.mergeAllWindows(_:)),
        "showProjectWindow": #selector(EditorWindowController.showProjectWindow(_:)),
        "showRunners": #selector(AppDelegate.showRunners(_:)),
        "bringAllToFront": #selector(NSApplication.arrangeInFront(_:)),
    ]
}
#endif
