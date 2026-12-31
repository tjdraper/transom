# C8. Git marks and images

**Phase C: The Mac app** · UI, 1 session

References like §3 point to [00-Info.md](00-Info.md).

- **Gutter marks** for lines changed since the last commit, from B2's text. Clicking one shows the old lines and can put them back.
- **They follow** commits and branch changes made in other apps.
- **Images** open in a tab. Other binary files offer to open in their own app.

**Done when:** marks are right after editing, committing elsewhere, and switching branches, and they work in a project that hasn't been trusted.

---

## Progress

- [x] Marks for lines that were added, changed, and removed, which follow typing, commits, and branches
- [x] The old lines, highlighted, and putting them back
- [x] Images, which can be zoomed
- [x] Other binary files, opened in their own app
- [x] Checked by hand on a scratch repository that was never trusted: editing, putting back, undoing, a commit and two branches from Git's own command, a folded change, and light and dark
- [x] Opening a copy of a binary file from another computer, checked by hand in an installed build: it opened, and was locked
- [x] The changes below, checked by hand on a scratch repository, in light and dark, and over a connection that was slowed down

## Changes after trying it

All of this was agreed after trying the slice in an installed build. What isn't mentioned here was tried too, and stays as it is.

**In this slice:**

- [x] **The gutter is set apart from the text,** with or without Git marks: a thin border on its right edge, in the indent guides' gray, and a background slightly darker than the text's in light mode, and slightly lighter in dark mode. The current line's highlight still crosses both, and the marks sit against the border.
- [x] **Added and changed are easier to tell apart.** The green and yellow are too muted and too close. Changed becomes blue, as in PHPStorm, and added a stronger green, both without transparency. The palette has no blue, so it's one for these marks only. Folded lines with a change inside use the blue too.
- [x] **A file that's new to Git says so,** since without marks it looks like one that matches the last commit. The gutter's border is green from top to bottom, thinner than the bars, and not something to click. The status bar says "New file". That includes a repository with no commits yet, for which `git/committed` now answers `noRepository`, the same as for no repository at all. So the spec, the fixtures, the runner, and every client change together. Files that are ignored, or in no repository, keep the plain border.
- [x] **Lines added after a last line with no newline show only as added.** Now that last line counts as changed, because it got a newline, and the added ones join it. A final newline that's added or removed by itself has no mark. Remove and Put Back still give every committed byte back, the missing newline included. This replaces what "A line includes its ending" says below about a newline at the end of a file.
- [x] **SVGs can be previewed.** They still open as code. A command, and a button, switch the tab between code, preview, and both side by side. The preview follows typing, before saving. macOS draws it, with no web view, and nothing in it can run or load anything.
- [x] **PDFs open in a tab,** for reading only, with PDFKit: every page, selecting and copying text, ⌘F to search, the images' zoom shortcuts, and the page number in the status bar. No forms or notes. A link asks before it opens the browser, and nothing in the file runs.
- [x] **A whole file isn't fetched to find out what it is.** A 37 MB PDF from another computer took about 20 seconds to say that it couldn't be shown, with nothing on screen, and about 8 to copy. `PictureReading` asks for one piece at a time, and copying for 8. So: read only the beginning first, fetch several pieces at a time, and show progress with a way to stop when it takes more than a moment.
- [x] **The Projects window's lines between rows are the same on every row.** On another computer's projects the line is only as wide as the computer's name, since a list starts it at the last label in the row. It should start at the project's name, in `OpeningProjects/ProjectsWindow.swift`.

**For the plan, and not built here:**

- [x] **A slice for the file tree's change marks,** which is [C9](19-C9-ChangeMarksInTheFileTree.md). §2 allows them now.
- [x] **Previewing `.icon` folders,** which is in [D6](33-D6-TheOtherLanguages.md).
- [x] **SVG and PDF previews, the new-file border, and the tree's marks** are in the Linux, iPad, and iPhone slices too.

- [x] The app is installed and notarized again.
- [x] It has been tried, all of it.

**After trying that:**

- [x] **Zooming an image or a preview can crash the app.** While it zooms, macOS can ask for a part outside the image to be drawn, and the squares behind it are then counted from an infinite position. Nothing is drawn there instead, with a test for it.
- [x] **The gutter is narrower,** since it took up too much room. The line numbers have room for two digits until a file needs more, and the folding arrows' part is smaller.
- [x] **The file tree stays where it is** when another tab comes to the front. Always Select Open File is off by default, and a choice that's been made stays.
- [x] **The runner is restarted when the app is replaced.** The one from the copy before went on running, and nothing said so. Unsaved edits are kept.
- [x] **⌘= and ⌘- did nothing in a preview** opened from the code by its button, since the menu still gave them to folding.

## Measured

On an M4 Mac, comparing 38,500 lines that differ in 1 of every 50 takes 2.4 ms, on another thread. Keeping the marks right adds nothing measurable to a key.

## Decisions

- **Comparing is in the core,** so every app marks the same lines. Lines that are typed in are compared again there and then, and more than 128 KB of them on another thread. Until that's done, they're one change.
- **A line includes its ending,** as it does to Git, so another kind of line ending is a change. The end of a file is the exception: a last line is the same with a newline and without one, and that has no mark. Putting back the lines after it also puts back whether it had one.
- **Lines next to each other that were changed and added are one change,** as in PHPStorm.
- **Added is green, changed is blue, and removed is a red arrow** between the lines. Lines removed after a last line with no newline have theirs below it. A folded line has the mark of what's changed inside it.
- **Shortcuts are PHPStorm's:** ⌃⌥⇧↓ and ⌃⌥⇧↑ to go between changes, and ⌥⌘Z to put back those at the cursors.
- **Files that aren't committed have no marks,** and neither do those the runner has no text for.
- **What a file is comes from its bytes, not its name.** One that isn't text is tried as an image. An SVG is text, so it opens as that.
- **The first 64 KB say what a file is.** Only an image or a PDF is read further, 8 pieces at a time, over a connection of its own, so a large one never holds up what's typed. The status bar shows how far it is after 300 ms, with a button that stops it.
- **An SVG's preview** is chosen in View > Preview, or with the buttons at the right of the breadcrumbs, for each tab. It's drawn at any size it's zoomed to, and starts as large as there's room for, since most are small icons. While the code can't be drawn, the last drawing stays, with a line that says so.
- **macOS draws an SVG on a thread of its own.** A test proves that nothing in one runs, reads a file, or uses the network.
- **A PDF starts at the width of its tab,** up to 150%. ⌘F finds in it, with Match Case only, since PDFKit has no more.
- **The app replaces its own runner.** When it connects to this Mac's, it compares the running process's code signature with the runner it carries, since two builds can share a version. One that differs is asked to stop, and launchd starts the new one. That's only when the runner is turned on, its own copy of the app is gone or replaced, and once each time the app opens. A Debug build never does it.
- **Only links to web pages open from a PDF,** after asking. One to a file, or to another app, only says where it leads. Its form fields can't be filled in.
- **⌘= and ⌘- zoom an image, a PDF, or a preview,** and ⌘0 shows its real size. They fold in the editor, where there's nothing to zoom.
- **A file that opening would run is only shown in Finder,** such as a program, a script, or a link to somewhere else, since nothing a project carries runs before it's trusted.
- **From another computer, the other app gets a copy** that's marked as a download, so macOS checks it, and locked, since changes to it would never get back.

## Limits

- **A file whose committed text is over 2 MB** has no marks, which is the runner's limit.
- **An image or a PDF that changes on disk** is read again when its tab or its window comes to the front, since the runner doesn't say when a file that isn't open as text changes.
- **An SVG that takes over 5 seconds to draw** isn't shown. macOS can't stop drawing one, so a file made to do harm uses a processor until the app quits.
- **A PDF whose bytes are all text** opens as text, as every file that is.
- **A PDF starts at its first page** after a relaunch.

## For the slices that build on this

- **C11:** `Document.compareWith` compares with any text, so Compare can use it. `DocumentView.putBack` takes the other side of one change.
- **C13:** `EditorTheme` has `added`, `modified`, and `removed`.
- **F2, F3:** a mark is 8 points wide, which is too narrow for a finger.
- **F2, F3:** `FileReading`, `PDFLinks`, and `SVGDrawing` hold the rules for what's read, followed, and drawn.
- **G2:** `Document` and `DocumentView` have all of comparing, going between changes, and putting them back. The Linux app asks for `git/committed` once a project is open, and again after `git/changed` and reconnecting.
