# C2. Project tabs, file tabs, and split editors

**Phase C: The Mac app** · UI, 2–3 sessions

References like §3 point to [00-Info.md](00-Info.md).

C1 used macOS's window tabs for files. macOS has only one level of them, so they go to projects here, and files get a tab bar of Transom's own.

## Project windows and their tabs

- **A project has one window.** Opening it again from anywhere brings that window forward.
- **Project windows can be tabs of one another,** as macOS's own window tabs: dragged out, merged, and reordered by macOS.
- **Whether a project opens in a tab or a window** follows "Prefer tabs when opening documents" in System Settings.
- **Project tabs always work, whatever that setting says.** It only chooses what opening does by default. PHPStorm hides its project tabs unless the setting is on, which is what to avoid.
- **Commands, always in the menus:** open a project in a new tab, or in a new window, show the next and previous project, move this project to a new window, merge all project windows, and show or hide the project tab bar.
- **Something to click, too:** the project's name in the toolbar opens a menu of the open and recent projects, with the same choice of a tab or a window. It's there even with one project open and no tab bar showing.
- **The project tabs run across the whole window,** above the tree. A full-height sidebar would push them to its right, so the tree is a pane below them.

## File tabs

- **Transom's own bar, above each editor,** made to look and behave like the system's, in light and dark mode: closing, reordering by dragging, scrolling when there are many, unsaved marks, and names with their folder when two files share one.
- **Pinned tabs** stay first, and every way of closing other tabs leaves them.
- **A tab's own menu** has the commands for it: close, close others, close those to the right, pin, split, move to a new window, copy its path, and show it in the tree.
- **Commands, always in the menus,** for all of that, and for the next and previous file tab (PHPStorm's ⇧⌘] and ⇧⌘[), a tab by its number, and reopening a closed one. The menus say Project Tab and File Tab, so the two levels are never confused.
- **VoiceOver and the keyboard** reach every tab and what it can do.

## Split editors

- **Split right or down,** as deep as there's room for, by command, from a tab's menu, or by dragging a tab to an editor's edge. The dividers resize.
- **A file dragged from the tree** opens where it's dropped: in the middle of an editor or on its tab bar as a tab, and at an edge as a split.
- **Each editor has its own tabs,** and tabs drag between them. Closing an editor's last tab closes that part, and the others take its room.
- **The same file can be open in several,** and in a file window. They share its text and undo, and what's typed in one shows in the others at once. Each has its own cursor, selection, and scroll position.
- **The core's `Document` is divided for this,** into the text, with its undo, and a view of it. C4's cursors and C7's folding belong to the view, so this comes before them.
- **The status bar** follows the editor being used, and so do Save, Go to Line, and the rest.

## File windows

- **A file tab dragged out,** or moved by command, gets a window of its own, with file tabs, splits, and a status bar, and no tree. It's never a second window of the project.
- **It belongs to its project:** its title names the project, a command brings the project's window forward, and Save All covers the whole project from either.
- **Closing the project's window closes its file windows too,** as in PHPStorm. Closing a file window closes only itself. Closing any of them loses no unsaved edits, since the runner keeps them (§5).
- **File windows are never project tabs,** so merging project windows leaves them alone. Tabs drag between them and the project's window.

## Saving

- **⌘S saves only the file being edited,** in whichever editor or window that is. C1's saves the whole project.
- **⌥⌘S is Save All,** for every unsaved file of the project, open or not.

## Relaunching

- **Everything comes back:** project windows and which are tabs of one another, file windows, splits and their sizes, and each editor's tabs, cursors, and scroll positions.
- **A window whose project is gone** from its runner doesn't come back, unless one of its files has unsaved edits. One whose runner can't be reached does, and waits.

**Done when:** with macOS's setting on Always and on Never, two projects can be tabs of one window and two windows again, by menu and by mouse. A file split in two and also in a file window stays the same text in all three while typing in any, ⌘S saves only that file, closing a project closes its file windows, and everything is back in place after quitting. §6's targets still hold with a file open in all three.

---

## Progress

- [x] A window for each project, as macOS's own tabs of one another, above the tree, with every command and the toolbar's menu
- [x] Tried with macOS's setting on Always and on Never: opened, moved out, merged, and dragged out and back
- [x] Transom's own file tabs: reordering, scrolling, pins, unsaved marks, repeated names, their own menu, and VoiceOver
- [x] Splits, by command and by dragging, to any depth there's room for
- [x] The core's `Document` divided into the text and its views
- [x] File windows, by command and by dragging out, which close with their project
- [x] ⌘S for one file, and ⌥⌘S for all of the project's, open or not
- [x] Everything back after quitting, and a project that's gone from its runner back only while a file of it is unsaved

## Measured

On an M4 Mac with a 60 Hz display, in a Release build.

| | Median | Worst |
| --- | --- | --- |
| A key, in 10,000 lines, in one editor | 2.8 ms | 3.5 ms |
| A key, in 10,000 lines, in three editors at once | 4.3 ms | 5.0 ms |

- **Opening a file** takes 3 to 16 ms, now that a tab isn't a window for macOS to make.
- **Launching** with a project's window, its splits, and three editors restored takes about 300 ms.

## Decisions

- **The file tree isn't one of the system's sidebars,** which are as tall as the window. It's an ordinary pane, still hidden and shown with ⌃⌘S.
- **Opening a file from the tree** shows it in the editor being used, even when another editor or a file window has it too. C1 went to the tab it was in.
- **Several files dragged from the tree** open together, with the last in front. At an edge they share one new editor. Folders among them are left out.
- **An unsaved file's tab has an orange dot where its close button goes.** With the pointer over the tab, the dot becomes an orange button with an ×, and a saved file's × is gray.
- **An editor has one tab for each file.** Dropping a second one there leaves the first, at the dropped one's cursor and scroll position.
- **Splitting by command shows the file on both sides.** Dragging moves the tab, or copies it with Option held. An editor's only tab, dragged to its own edge, shows on both sides.
- **Undo is the file's,** so ⌘Z in any editor takes back the last change, wherever it was made, and goes there.
- **A tab dropped anywhere but on an editor of its project gets a window,** and Escape puts it back.
- **⌘W without a file open closes the project.** ⇧⌘W closes the window with all of its projects.
- **Shortcuts PHPStorm doesn't set:** ⌥⌘1 to ⌥⌘8 for a file tab by its number, and ⌥⌘9 for the last. ⌥⇥ goes to the next editor, as in PHPStorm. ⌃⇥ stays macOS's own, for project tabs.
- **A project whose folder is missing still comes back,** since its disk may only be disconnected. One that isn't on the runner's list doesn't.

## Limits

- An app that switches windows with ⌥⇥, such as AltTab, takes that shortcut before Transom sees it. The menu still works, and C10 lets it be changed.
- Windows left open by a build from before this slice don't come back once. Unsaved edits aren't affected.
- Only each editor's main cursor comes back after a relaunch, not several.
- Closing a project's window and opening it again still starts with no tabs.

## For the slices that build on this

- **C3:** highlighting belongs to the core's `Document`, since it's the same in every view. A `DocumentView`'s fragments are what carry the styles.
- **C4 and C7:** cursors, selections, wrapping, and folding belong to `DocumentView`. A view hears of every change through `linesChanged` and `moveSelections`.
- **C8:** `EditorPart` shows a tab's `EditorView`, and an image needs another kind of view there.
- **C10:** a file tab's own menu is made from the command list. `FileTabMenu` says which tab a command is about.
- **C11:** `OpenFile` is shared by every tab with the file, so a conflict's bar has to show in each of them.
- **C12:** open a file with `EditorArea.open`, in the window being used.
- **F2:** `EditorArea` and its tabs are AppKit's. `EditorAreaRecord` isn't.

## Added later: the size of a new window

- [x] **A file tab that gets a window of its own keeps the size of the editor it was in,** without the file tree or other splits that were beside it, whether it's dragged out or moved by the command. It's moved over where the screen has no room for it, and made smaller only when the screen is.

## Added later: shortcuts and lines on file tabs

- [x] **Each file tab shows its shortcut,** dimmed, at its right end, such as `⌥⌘1`. The close button and the unsaved dot stay on the left.
  - Always there, with no key to hold first, but only in the editor in use when it's split, since that's where the shortcuts work.
  - It's the shortcut the command has now, the first when there are several, and nothing when it has none. It changes as soon as the shortcut does, from another device too.
  - The first eight tabs have theirs, and the last tab has that of Last File Tab when it's past the eighth. Any others show nothing.
  - It always shows, however narrow the tab is. The name is cut short to make room.
  - VoiceOver says it with the tab's name.
- [x] **A setting, Shortcuts on Tabs,** on by default, in Settings > Editor and the View menu, shared or only on one device as the others are (C14).
- [x] **A thin line between two file tabs,** as macOS's own window tabs have. There's none on either side of the tab in front. Look at what the system's do beside a tab under the pointer and while one is dragged, and do the same.
- [x] Tried in the app, in light and dark, with split editors, pinned tabs, and too many tabs to fit.

**What the system's tabs do,** and file tabs now do too:

- There's no line on either side of the tab in front, or of the one under the pointer.
- While a tab is dragged, there's none on either side of the place it would go. The lines stay where they are as the other tabs move past.

**Decisions:**

- **A name moves over for its shortcut,** so it isn't always in the middle of a narrow tab. Only when that isn't enough is it cut short.
- **The shortcut is never left out for want of room,** since a long name is cut short anyway.
- **A pin goes before the shortcut.**

## Added later: scratch files

- [x] **New Scratch File,** on ⌥⌘N, opens an empty one in the window in front, or in a window of its own when there's none. It's on that window's runner.
- [x] **File > Scratch Files** lists all of them, open or not, on every runner.
- [x] **Closing one keeps it,** without a question, and an empty one goes away. Delete Scratch File… asks first, and is refused while another device has it open.
- [x] **⌘S asks where to save it,** starting in the project's folder. Save All leaves scratch files alone.
- [x] **The language chosen for one** comes back with its tab, since its name doesn't say what it is.
- [x] Tried in the app: typing, quitting, a runner that was killed, saving as a file, closing, and deleting

**Decisions:**

- **The runner holds them,** as documents whose path nothing is ever at (§9 of the protocol's spec). Nothing but Save As writes one to a file.
- **They're in no project's list of unsaved files,** and not in its search or its recent files.

**Limits:**

- **The language is kept only with the tab,** so one that's closed and opened from the menu is plain text again.
- **A name is used again** once the scratch file that had it was saved or deleted.
