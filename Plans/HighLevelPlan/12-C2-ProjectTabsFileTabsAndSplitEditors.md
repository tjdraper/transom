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
- **Each editor has its own tabs,** and tabs drag between them. Closing an editor's last tab closes that part, and the others take its room.
- **The same file can be open in several,** and in a file window. They share its text and undo, and what's typed in one shows in the others at once. Each has its own cursor, selection, and scroll position.
- **The core's `Document` is divided for this,** into the text, with its undo, and a view of it. C4's cursors and C5's folding belong to the view, so this comes before them.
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
