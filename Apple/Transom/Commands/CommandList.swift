#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

extension Command {
    /// Every command, in the order the menus show them.
    static let all: [Command] = app + openingAndSaving + closing + file + languages + textFormat + edit
        + finding + lines + selection + view + display + previews + pictures + navigate + changes + code + folding
        + window + fileTabs + projectTabs + otherWindows

    /// The value of the command that shows the last tab, whichever number it is.
    static let lastTab = "last"

    private static let app = [
        Command(
            id: "about", title: String(localized: "About Transom"), place: .app,
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:))
        ),
        Command(
            id: "hide", title: String(localized: "Hide Transom"), place: .app,
            action: #selector(NSApplication.hide(_:)), shortcut: Shortcut("h"), startsGroup: true
        ),
        Command(
            id: "hideOthers", title: String(localized: "Hide Others"), place: .app,
            action: #selector(NSApplication.hideOtherApplications(_:)), shortcut: Shortcut("h", [.command, .option])
        ),
        Command(
            id: "showAll", title: String(localized: "Show All"), place: .app,
            action: #selector(NSApplication.unhideAllApplications(_:))
        ),
        Command(
            id: "quit", title: String(localized: "Quit Transom"), place: .app,
            action: #selector(NSApplication.terminate(_:)), shortcut: Shortcut("q"), startsGroup: true
        ),
    ]

    private static let openingAndSaving = [
        Command(
            id: "newFile", title: String(localized: "New File…"), place: .file,
            action: #selector(FileTreePane.newFile(_:)), shortcut: Shortcut("n"), contextMenus: [.fileTree]
        ),
        Command(
            id: "newFolder", title: String(localized: "New Folder…"), place: .file,
            action: #selector(FileTreePane.newFolder(_:)), shortcut: Shortcut("n", [.command, .shift]),
            contextMenus: [.fileTree]
        ),
        Command(
            id: "openFolder", title: String(localized: "Open…"), place: .file,
            action: #selector(AppDelegate.openFolder(_:)), shortcut: Shortcut("o"), startsGroup: true
        ),
        Command(
            id: "showProjects", title: String(localized: "Recent Projects"), place: .file,
            action: #selector(AppDelegate.showProjects(_:)), shortcut: Shortcut("o", [.command, .option, .shift])
        ),
        Command(
            id: "openProjectInTab", title: String(localized: "Open Project in New Tab…"), place: .file,
            action: #selector(AppDelegate.openProjectInTab(_:))
        ),
        Command(
            id: "openProjectInWindow", title: String(localized: "Open Project in New Window…"), place: .file,
            action: #selector(AppDelegate.openProjectInWindow(_:))
        ),
        Command(
            id: "openChosen", title: String(localized: "Open Selected Files"), place: .file,
            action: #selector(FileTreePane.openChosen(_:)), shortcut: Shortcut("\u{F701}"),
            contextMenus: [.fileTree]
        ),
        Command(
            id: "save", title: String(localized: "Save"), place: .file,
            action: #selector(EditorWindowController.save(_:)), shortcut: Shortcut("s"), startsGroup: true
        ),
        Command(
            id: "saveAll", title: String(localized: "Save All"), place: .file,
            action: #selector(EditorWindowController.saveAll(_:)), shortcut: Shortcut("s", [.command, .option])
        ),
    ]

    private static let closing = [
        Command(
            id: "closeTab", title: String(localized: "Close File Tab"), place: .file,
            action: #selector(EditorWindowController.closeTab(_:)), shortcut: Shortcut("w"), startsGroup: true,
            contextMenus: [.fileTab]
        ),
        Command(
            id: "closeOtherTabs", title: String(localized: "Close Other File Tabs"), place: .file,
            action: #selector(EditorWindowController.closeOtherTabs(_:)),
            shortcut: Shortcut("w", [.command, .option]), contextMenus: [.fileTab]
        ),
        Command(
            id: "closeTabsToRight", title: String(localized: "Close File Tabs to the Right"), place: .file,
            action: #selector(EditorWindowController.closeTabsToRight(_:)), contextMenus: [.fileTab]
        ),
        Command(
            id: "reopenClosedTab", title: String(localized: "Reopen Closed File Tab"), place: .file,
            action: #selector(EditorWindowController.reopenClosedTab(_:)), shortcut: Shortcut("t", [.command, .shift])
        ),
        Command(
            id: "closeWindow", title: String(localized: "Close Window"), place: .file,
            action: #selector(AppDelegate.closeWindow(_:)), shortcut: Shortcut("w", [.command, .shift])
        ),
        Command(
            id: "closeProject", title: String(localized: "Close Project"), place: .file,
            action: #selector(EditorWindowController.closeProject(_:))
        ),
    ]

    private static let file = [
        Command(
            id: "renameFile", title: String(localized: "Rename"), place: .file,
            action: #selector(FileTreePane.renameFile(_:)), startsGroup: true, contextMenus: [.fileTree]
        ),
        Command(
            id: "duplicateFile", title: String(localized: "Duplicate"), place: .file,
            action: #selector(FileTreePane.duplicateFile(_:)), contextMenus: [.fileTree]
        ),
        Command(
            id: "moveToTrash", title: String(localized: "Move to Trash"), place: .file,
            action: #selector(FileTreePane.moveToTrash(_:)), shortcut: Shortcut("\u{8}"), contextMenus: [.fileTree]
        ),
        Command(
            id: "showInFinder", title: String(localized: "Show in Finder"), place: .file,
            action: #selector(FileTreePane.showInFinder(_:)), startsGroup: true, contextMenus: [.fileTree]
        ),
        Command(
            id: "openElsewhere", title: String(localized: "Open in Its Own App"), place: .file,
            action: #selector(EditorWindowController.openElsewhere(_:)), contextMenus: [.fileTab]
        ),
        Command(
            id: "saveCopy", title: String(localized: "Save a Copy…"), place: .file,
            action: #selector(FileTreePane.saveCopy(_:)), contextMenus: [.fileTree]
        ),
        Command(
            id: "copyPath", title: String(localized: "Copy Path"), place: .file,
            action: #selector(FileTreePane.copyPath(_:)), shortcut: Shortcut("c", [.command, .shift]),
            contextMenus: [.fileTree, .fileTab]
        ),
        Command(
            id: "copyRelativePath", title: String(localized: "Copy Path in Project"), place: .file,
            action: #selector(FileTreePane.copyRelativePath(_:)), shortcut: Shortcut("c", [.command, .option, .shift]),
            contextMenus: [.fileTree, .fileTab]
        ),
    ]

    private static let languages = transom.Language.all.enumerated().map { index, language in
        Command(
            id: "language.\(language.id())", title: language.title, place: .file,
            action: #selector(EditorWindowController.setLanguage(_:)), submenu: .language, value: String(language.id()),
            startsGroup: index == 0
        )
    }

    private static let textFormat = [2, 4, 8].map { columns in
        Command(
            id: "indentation.spaces\(columns)", title: String(localized: "\(columns) Spaces"), place: .file,
            action: #selector(EditorWindowController.setIndentation(_:)), submenu: .indentation, value: "\(columns)"
        )
    } + [
        Command(
            id: "indentation.tabs", title: String(localized: "Tabs"), place: .file,
            action: #selector(EditorWindowController.setIndentation(_:)), submenu: .indentation, value: "tabs"
        ),
    ] + LineEndingName.allCases.map { ending in
        Command(
            id: "lineEndings.\(ending.rawValue)", title: ending.longTitle, place: .file,
            action: #selector(EditorWindowController.convertLineEndings(_:)), submenu: .lineEndings,
            value: ending.rawValue
        )
    } + EncodingName.allCases.map { encoding in
        Command(
            id: "encoding.\(encoding.rawValue)", title: encoding.title, place: .file,
            action: #selector(EditorWindowController.setEncoding(_:)), submenu: .encoding, value: encoding.rawValue
        )
    } + EncodingName.allCases.map { encoding in
        Command(
            id: "rereadAs.\(encoding.rawValue)", title: encoding.title, place: .file,
            action: #selector(EditorWindowController.readAgain(_:)), submenu: .rereadAs, value: encoding.rawValue
        )
    }

    private static let edit = [
        Command(
            id: "undo", title: String(localized: "Undo"), place: .edit,
            action: Selector(("undo:")), shortcut: Shortcut("z")
        ),
        Command(
            id: "redo", title: String(localized: "Redo"), place: .edit,
            action: Selector(("redo:")), shortcut: Shortcut("z", [.command, .shift])
        ),
        Command(
            id: "cut", title: String(localized: "Cut"), place: .edit,
            action: #selector(NSText.cut(_:)), shortcut: Shortcut("x"), startsGroup: true, contextMenus: [.editor]
        ),
        Command(
            id: "copy", title: String(localized: "Copy"), place: .edit,
            action: #selector(NSText.copy(_:)), shortcut: Shortcut("c"), contextMenus: [.editor, .fileTree]
        ),
        Command(
            id: "paste", title: String(localized: "Paste"), place: .edit,
            action: #selector(NSText.paste(_:)), shortcut: Shortcut("v"), contextMenus: [.editor, .fileTree]
        ),
        Command(
            id: "pasteAsIs", title: String(localized: "Paste Without Indenting"), place: .edit,
            action: #selector(EditorCanvas.pasteAsIs(_:)), shortcut: Shortcut("v", [.command, .option, .shift])
        ),
        Command(
            id: "selectAll", title: String(localized: "Select All"), place: .edit,
            action: #selector(NSResponder.selectAll(_:)), shortcut: Shortcut("a"), contextMenus: [.editor]
        ),
    ]

    private static let view = [
        Command(
            id: "toggleFileTree", title: String(localized: "Hide File Tree"), place: .view,
            action: #selector(NSSplitViewController.toggleSidebar(_:)), shortcut: Shortcut("s", [.command, .control])
        ),
        Command(
            id: "focusFileTree", title: String(localized: "Go to File Tree"), place: .view,
            action: #selector(EditorWindowController.focusFileTree(_:)), shortcut: Shortcut("1")
        ),
        Command(
            id: "revealOpenFile", title: String(localized: "Select File in Tree"), place: .view,
            action: #selector(EditorWindowController.revealOpenFile(_:)), startsGroup: true,
            contextMenus: [.fileTab]
        ),
        Command(
            id: "followOpenFile", title: String(localized: "Always Select Open File"), place: .view,
            action: #selector(AppDelegate.toggleFollowingOpenFile(_:))
        ),
        Command(
            id: "toggleProjectTabBar", title: String(localized: "Show Project Tab Bar"), place: .view,
            action: #selector(NSWindow.toggleTabBar(_:)), startsGroup: true
        ),
        Command(
            id: "showAllProjectTabs", title: String(localized: "Show All Project Tabs"), place: .view,
            action: #selector(NSWindow.toggleTabOverview(_:)), shortcut: Shortcut("\\", [.command, .shift])
        ),
    ]

    private static let navigate = [
        Command(
            id: "goToLine", title: String(localized: "Go to Line…"), place: .navigate,
            action: #selector(EditorWindowController.goToLine(_:)), shortcut: Shortcut("l")
        ),
        Command(
            id: "goToMatchingBracket", title: String(localized: "Go to Matching Bracket"), place: .navigate,
            action: #selector(EditorCanvas.goToMatchingBracket(_:)), shortcut: Shortcut("m", .control)
        ),
        Command(
            id: "goToBreadcrumbs", title: String(localized: "Go to Breadcrumbs"), place: .navigate,
            action: #selector(EditorWindowController.goToBreadcrumbs(_:)),
            shortcut: Shortcut("\u{F700}", [.command, .control])
        ),
    ]

    private static let window = [
        Command(
            id: "minimize", title: String(localized: "Minimize"), place: .window,
            action: #selector(NSWindow.performMiniaturize(_:)), shortcut: Shortcut("m")
        ),
        Command(
            id: "zoom", title: String(localized: "Zoom"), place: .window, action: #selector(NSWindow.performZoom(_:))
        ),
    ]

    private static let fileTabs = [
        Command(
            id: "nextFileTab", title: String(localized: "Show Next File Tab"), place: .window,
            action: #selector(EditorWindowController.showNextTab(_:)), shortcut: Shortcut("]", [.command, .shift]),
            startsGroup: true
        ),
        Command(
            id: "previousFileTab", title: String(localized: "Show Previous File Tab"), place: .window,
            action: #selector(EditorWindowController.showPreviousTab(_:)), shortcut: Shortcut("[", [.command, .shift])
        ),
    ] + (1 ... 8).map { number in
        Command(
            id: "fileTab.\(number)", title: String(localized: "File Tab \(number)"), place: .window,
            action: #selector(EditorWindowController.showTabByNumber(_:)),
            shortcut: Shortcut("\(number)", [.command, .option]), submenu: .showFileTab, value: "\(number)"
        )
    } + [
        Command(
            id: "fileTab.last", title: String(localized: "Last File Tab"), place: .window,
            action: #selector(EditorWindowController.showTabByNumber(_:)),
            shortcut: Shortcut("9", [.command, .option]), submenu: .showFileTab, value: lastTab
        ),
        Command(
            id: "pinTab", title: String(localized: "Pin File Tab"), place: .window,
            action: #selector(EditorWindowController.togglePin(_:)), startsGroup: true, contextMenus: [.fileTab]
        ),
        Command(
            id: "splitRight", title: String(localized: "Split Right"), place: .window,
            action: #selector(EditorWindowController.splitRight(_:)), contextMenus: [.fileTab]
        ),
        Command(
            id: "splitDown", title: String(localized: "Split Down"), place: .window,
            action: #selector(EditorWindowController.splitDown(_:)), contextMenus: [.fileTab]
        ),
        Command(
            id: "moveTabToNewWindow", title: String(localized: "Move File Tab to New Window"), place: .window,
            action: #selector(EditorWindowController.moveTabToFileWindow(_:)), contextMenus: [.fileTab]
        ),
        Command(
            id: "nextEditor", title: String(localized: "Go to Next Editor"), place: .window,
            action: #selector(EditorWindowController.showNextEditor(_:)), shortcut: Shortcut("\t", .option)
        ),
        Command(
            id: "previousEditor", title: String(localized: "Go to Previous Editor"), place: .window,
            action: #selector(EditorWindowController.showPreviousEditor(_:)),
            shortcut: Shortcut("\t", [.option, .shift])
        ),
    ]

    // macOS adds these to the menus itself when they're missing, without saying which tabs they mean.
    private static let projectTabs = [
        Command(
            id: "nextProjectTab", title: String(localized: "Show Next Project Tab"), place: .window,
            action: #selector(NSWindow.selectNextTab(_:)), shortcut: Shortcut("\t", .control), startsGroup: true
        ),
        Command(
            id: "previousProjectTab", title: String(localized: "Show Previous Project Tab"), place: .window,
            action: #selector(NSWindow.selectPreviousTab(_:)), shortcut: Shortcut("\t", [.control, .shift])
        ),
        Command(
            id: "moveProjectToNewWindow", title: String(localized: "Move Project to New Window"), place: .window,
            action: #selector(NSWindow.moveTabToNewWindow(_:))
        ),
        Command(
            id: "mergeProjectWindows", title: String(localized: "Merge All Project Windows"), place: .window,
            action: #selector(NSWindow.mergeAllWindows(_:))
        ),
        Command(
            id: "showProjectWindow", title: String(localized: "Show Project’s Window"), place: .window,
            action: #selector(EditorWindowController.showProjectWindow(_:))
        ),
    ]

    private static let otherWindows = [
        Command(
            id: "showRunners", title: String(localized: "Runners"), place: .window,
            action: #selector(AppDelegate.showRunners(_:)), startsGroup: true
        ),
        Command(
            id: "bringAllToFront", title: String(localized: "Bring All to Front"), place: .window,
            action: #selector(NSApplication.arrangeInFront(_:)), startsGroup: true
        ),
    ]
}
#endif
