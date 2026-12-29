#if os(macOS)
import AppKit
import TransomCore

extension Command {
    /// Every command, in the order the menus show them.
    static let all: [Command] = app + file + textFormat + edit + view + navigate + window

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

    private static let file = [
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
            id: "openChosen", title: String(localized: "Open Selected Files"), place: .file,
            action: #selector(FileTreePane.openChosen(_:)), shortcut: Shortcut("\u{F701}"),
            contextMenus: [.fileTree]
        ),
        Command(
            id: "save", title: String(localized: "Save All"), place: .file,
            action: #selector(TabWindowController.saveAll(_:)), shortcut: Shortcut("s"), startsGroup: true
        ),
        Command(
            id: "closeTab", title: String(localized: "Close Tab"), place: .file,
            action: #selector(TabWindowController.closeTab(_:)), shortcut: Shortcut("w"), startsGroup: true
        ),
        Command(
            id: "closeOtherTabs", title: String(localized: "Close Other Tabs"), place: .file,
            action: #selector(TabWindowController.closeOtherTabs(_:)), shortcut: Shortcut("w", [.command, .option])
        ),
        Command(
            id: "closeWindow", title: String(localized: "Close Window"), place: .file,
            action: #selector(AppDelegate.closeWindow(_:)), shortcut: Shortcut("w", [.command, .shift])
        ),
        Command(
            id: "reopenClosedTab", title: String(localized: "Reopen Closed Tab"), place: .file,
            action: #selector(TabWindowController.reopenClosedTab(_:)), shortcut: Shortcut("t", [.command, .shift])
        ),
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
            id: "copyPath", title: String(localized: "Copy Path"), place: .file,
            action: #selector(FileTreePane.copyPath(_:)), shortcut: Shortcut("c", [.command, .shift]),
            contextMenus: [.fileTree]
        ),
        Command(
            id: "copyRelativePath", title: String(localized: "Copy Path in Project"), place: .file,
            action: #selector(FileTreePane.copyRelativePath(_:)), shortcut: Shortcut("c", [.command, .option, .shift]),
            contextMenus: [.fileTree]
        ),
    ]

    private static let textFormat = [2, 4, 8].map { columns in
        Command(
            id: "indentation.spaces\(columns)", title: String(localized: "\(columns) Spaces"), place: .file,
            action: #selector(TabWindowController.setIndentation(_:)), submenu: .indentation, value: "\(columns)"
        )
    } + [
        Command(
            id: "indentation.tabs", title: String(localized: "Tabs"), place: .file,
            action: #selector(TabWindowController.setIndentation(_:)), submenu: .indentation, value: "tabs"
        ),
    ] + LineEndingName.allCases.map { ending in
        Command(
            id: "lineEndings.\(ending.rawValue)", title: ending.longTitle, place: .file,
            action: #selector(TabWindowController.convertLineEndings(_:)), submenu: .lineEndings,
            value: ending.rawValue
        )
    } + EncodingName.allCases.map { encoding in
        Command(
            id: "encoding.\(encoding.rawValue)", title: encoding.title, place: .file,
            action: #selector(TabWindowController.setEncoding(_:)), submenu: .encoding, value: encoding.rawValue
        )
    } + EncodingName.allCases.map { encoding in
        Command(
            id: "rereadAs.\(encoding.rawValue)", title: encoding.title, place: .file,
            action: #selector(TabWindowController.readAgain(_:)), submenu: .rereadAs, value: encoding.rawValue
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
            action: #selector(NSText.copy(_:)), shortcut: Shortcut("c"), contextMenus: [.editor]
        ),
        Command(
            id: "paste", title: String(localized: "Paste"), place: .edit,
            action: #selector(NSText.paste(_:)), shortcut: Shortcut("v"), contextMenus: [.editor]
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
            action: #selector(TabWindowController.focusFileTree(_:)), shortcut: Shortcut("1")
        ),
        Command(
            id: "revealOpenFile", title: String(localized: "Select Open File in Tree"), place: .view,
            action: #selector(TabWindowController.revealOpenFile(_:)), startsGroup: true
        ),
        Command(
            id: "followOpenFile", title: String(localized: "Always Select Open File"), place: .view,
            action: #selector(AppDelegate.toggleFollowingOpenFile(_:))
        ),
    ]

    private static let navigate = [
        Command(
            id: "goToLine", title: String(localized: "Go to Line…"), place: .navigate,
            action: #selector(TabWindowController.goToLine(_:)), shortcut: Shortcut("l")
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
        Command(
            id: "pinTab", title: String(localized: "Pin Tab"), place: .window,
            action: #selector(TabWindowController.togglePin(_:)), startsGroup: true
        ),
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
