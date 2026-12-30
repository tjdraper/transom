# C1. Windows, the file tree, tabs, and the status bar

**Phase C: The Mac app** · UI, 2–3 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **One project for each window,** with a list of recent projects from every runner to open one.
- **Runners:** this computer's, and adding, pairing, and naming others.
- **The file tree:** collapsible, with keyboard navigation, creating, renaming, moving by dragging, deleting, and Show in Finder for this computer's files. Ignored files are dimmed. It can follow the open file.
- **Tabs:** the system's own look and behavior, with unsaved marks, reordering, dragging out to a new window, pinning, and reopening a closed one.
- **The status bar** from §9, with places for linting and indexing that D3 and D5 fill in, and a count of files with unsaved changes, open or not.
- **Restoring** windows, tabs, cursor positions, and scroll positions after a relaunch.
- **A lost connection** shows quietly in the status bar. Open files stay editable (§5).

**Done when:** you can open a project on another computer's runner, browse it, open files in tabs, quit, and come back to the same place.

---

## Progress

- [x] A project's window, with recent projects from every runner, and a folder picker for each
- [x] This Mac's runner over its socket, and others by pairing, naming, and removing them
- [x] The file tree, with every operation, dragging, undo for moves and renames, and following the open file
- [x] Tabs, with unsaved marks, pinning, reopening, and dragging out
- [x] The status bar, with room for linting, indexing, and problems
- [x] A first editor: typing, selecting, undo, and saving, on A2's drawing
- [x] Windows, tabs, cursors, scroll positions, and the tree come back after quitting
- [x] Tried with a runner on a Linux computer over Tailscale: browsed, edited, cut off, quit while cut off, and back in the same place with the edits, which then reached the runner
- [x] The app and the runner both killed with an edit unsent: nothing lost
- [x] In an installed copy: pairing, the key read back from the keychain after a relaunch, and a revoked Mac told so

## Measured

On an M4 Mac with a 60 Hz display, in a Release build.

| | Median | Worst |
| --- | --- | --- |
| A key, in a file of a few lines | 2.8 ms | 4.1 ms |
| A key, in 10,000 lines | 3.1 ms | 4.9 ms |
| A key, in 1 MB on one line | 3.7 ms | 6.2 ms |

- **A file's text is on screen in about 30 ms,** 20 to 25 of them macOS making the tab. All of a small one is there by then, and all of 10,000 lines by 54 ms.
- **Launching** with a window restored takes about 240 ms.
- **A 39 MB log** took 2.2 seconds in a Debug build. It hasn't been timed in a Release one.
- **Scrolling** hasn't been measured again since A2.

## Decisions

**C2 replaces the ones about tabs and the shared tree.** Files get a tab bar of Transom's own, and macOS's tabs hold projects. Closing the last file still leaves the project's window open.

- **Tabs are macOS's own window tabs,** so each tab is a window, with the project's identifier keeping projects apart. macOS does the reordering, dragging out, and merging. The tab bar sits to the right of the tree.
- **A window's tabs share one tree,** which moves to whichever is in front, so changing tabs never scrolls it or closes a folder. A tab dragged out gets its own, left the same way.
- **A file is open in one tab at a time,** across every window. Opening it again brings that tab forward.
- **Closing the last file leaves the project's window open.** Closing it again closes the window.
- **Pinned tabs** move before the others, and Transom's Close Other Tabs leaves them. The one in macOS's own tab menu doesn't.
- **What's typed never waits for the session.** The editor and the client's session, which is off the main thread, share a small locked box. A change from elsewhere is let through only while nothing typed is on its way, which is §9's rule in the spec. A test types, composes, drops the connection, and relaunches at random, and compares every byte.
- **Unsent edits are kept as changes** from a text written once, so typing in a large file doesn't write all of it for every key.
- **Trying to connect again:** this Mac's runner is noticed by its socket appearing. Nothing announces that another computer is back, so a timer tries, waiting longer each time up to 5 minutes. Waking, changing networks, and coming back to the app all try at once.
- **⌘S saves every unsaved file of the project** for now. C2 changes it to the file being edited, with Save All on ⌥⌘S.
- **The tree leaves out `.git` and `.DS_Store`,** as PHPStorm does. It stays where it is when another file comes to the front, unless Always Select Open File is turned on.
- **Pairing needs a build signed for a team,** since only that has a keychain group of its own. `Signing.template.xcconfig` has the setting.

## Limits

- After a crash, the windows come back as macOS last recorded them, which can be a little behind. Edits aren't affected.
- Closing a project's window and opening the project again starts with no tabs.
- A conflict only shows as “Changed in two places” in the status bar, and can't be settled until C11.

## For the slices that build on this

- **C2:** a file's text, cursor, and scroll position are all in the core's one `Document`, and a `DocumentLink` expects one editor, so a file can only be shown in one place.
- **C3:** `LanguageName` is a stand-in that only names a language. The core's `Document` has no highlighting, and its fragments carry no styles, so bring those from the prototype.
- **C4:** Tab types an indent in place of a selection instead of indenting its lines, and dragging past the window's edge scrolls only as the mouse moves.
- **C7:** wrapping is in the core and tested, with nothing to turn it on. Folding was left in the prototype.
- **C10:** `Commands/CommandList.swift` is the one list. The menus, the tree's menu, and the status bar's are made from it.
- **C11:** `Document.applyArriving` makes an outside change as one undo step, and keeps the selection and scroll position.
- **C14:** the app can't yet show this Mac's own pairing code, addresses, or devices, which still need `transom pair`, `transom listen`, and `transom devices`.
- **D3 and D5:** `StatusBar.Item` has the empty places.
- **F2:** everything here is for the Mac. TransomKit's client, its links, and the kept edits are shared.
