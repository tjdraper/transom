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
- [ ] The changes below

## Changes after trying it

All of this was agreed after trying the slice in an installed build. What isn't mentioned here was tried too, and stays as it is.

**In this slice:**

- [ ] **The gutter is set apart from the text,** with or without Git marks: a thin border on its right edge, in the indent guides' gray, and a background slightly darker than the text's in light mode, and slightly lighter in dark mode. The current line's highlight still crosses both, and the marks sit against the border.
- [ ] **Added and changed are easier to tell apart.** The green and yellow are too muted and too close. Changed becomes blue, as in PHPStorm, and added a stronger green, both without transparency. The palette has no blue, so it's one for these marks only. Folded lines with a change inside use the blue too.
- [ ] **A file that's new to Git says so,** since without marks it looks like one that matches the last commit. The gutter's border is green from top to bottom, thinner than the bars, and not something to click. The status bar says "New file". That includes a repository with no commits yet, for which `git/committed` now answers `noRepository`, the same as for no repository at all. So the spec, the fixtures, the runner, and every client change together. Files that are ignored, or in no repository, keep the plain border.
- [ ] **Lines added after a last line with no newline show only as added.** Now that last line counts as changed, because it got a newline, and the added ones join it. A final newline that's added or removed by itself has no mark. Remove and Put Back still give every committed byte back, the missing newline included. This replaces what "A line includes its ending" says below about a newline at the end of a file.
- [ ] **SVGs can be previewed.** They still open as code. A command, and a button, switch the tab between code, preview, and both side by side. The preview follows typing, before saving. macOS draws it, with no web view, and nothing in it can run or load anything.
- [ ] **PDFs open in a tab,** for reading only, with PDFKit: every page, selecting and copying text, ⌘F to search, the images' zoom shortcuts, and the page number in the status bar. No forms or notes. A link asks before it opens the browser, and nothing in the file runs.
- [ ] **A whole file isn't fetched to find out what it is.** A 37 MB PDF from another computer took about 20 seconds to say that it couldn't be shown, with nothing on screen, and about 8 to copy. `PictureReading` asks for one piece at a time, and copying for 8. So: read only the beginning first, fetch several pieces at a time, and show progress with a way to stop when it takes more than a moment.
- [ ] **The Projects window's lines between rows are the same on every row.** On another computer's projects the line is only as wide as the computer's name, since a list starts it at the last label in the row. It should start at the project's name, in `OpeningProjects/ProjectsWindow.swift`.

**For the plan, and not built here:**

- [ ] **A slice for the file tree's change marks,** numbered to come soon after this one, with the files after it renumbered. A dot to the right of a file's name, blue for changed and green for new, as in the gutter, and on every folder with one inside. A folder with both is blue. The orange dot goes on meaning unsaved. The runner has to compare the whole project with the last commit, without running Git, without polling, and quickly in a project with hundreds of thousands of ignored files. §2 changes to allow it.
- [ ] **A slice, or part of one, for previewing `.icon` folders,** after D1. Xcode's Icon Composer has a command-line tool, `ictool`, that draws one for each platform, and as default, dark, or tinted. The runner runs it, so it needs a Mac with Xcode, and a trusted project. A click still expands the folder, and Preview Icon is in its menu.
- [ ] **SVG and PDF previews, the new-file border, and the tree's marks** go in the Linux, iPad, and iPhone slices too. Linux needs Qt's PDF view looked at.

Then the app is installed and notarized again, to be tried.

## Measured

On an M4 Mac, comparing 38,500 lines that differ in 1 of every 50 takes 2.4 ms, on another thread. Keeping the marks right adds nothing measurable to a key.

## Decisions

- **Comparing is in the core,** so every app marks the same lines. Lines that are typed in are compared again there and then, and more than 128 KB of them on another thread. Until that's done, they're one change.
- **A line includes its ending,** as it does to Git. So a newline added at the end of a file, or another kind of line ending, is a change, and putting lines back gives every byte as it was.
- **Lines next to each other that were changed and added are one change,** as in PHPStorm.
- **Added is green, changed is yellow, and removed is a red arrow** between the lines. A folded line has the mark of what's changed inside it.
- **Shortcuts are PHPStorm's:** ⌃⌥⇧↓ and ⌃⌥⇧↑ to go between changes, and ⌥⌘Z to put back those at the cursors.
- **Files that aren't committed have no marks,** and neither do those the runner has no text for.
- **What a file is comes from its bytes, not its name.** One that isn't text is tried as an image. An SVG is text, so it opens as that.
- **An image is read over a connection of its own,** so a large one never holds up what's typed.
- **⌘= and ⌘- zoom an image,** and ⌘0 shows its real size. They fold in the editor, where there's nothing to zoom.
- **A file that opening would run is only shown in Finder,** such as a program, a script, or a link to somewhere else, since nothing a project carries runs before it's trusted.
- **From another computer, the other app gets a copy** that's marked as a download, so macOS checks it, and locked, since changes to it would never get back.

## Limits

- **A file whose committed text is over 2 MB** has no marks, which is the runner's limit.
- **An image that changes on disk** is read again when its tab or its window comes to the front, since the runner doesn't say when a file that isn't open as text changes.

## For the slices that build on this

- **C10:** `Document.compareWith` compares with any text, so Compare can use it. `DocumentView.putBack` takes the other side of one change.
- **C12:** `EditorTheme` has `added`, `modified`, and `removed`.
- **F2, F3:** a mark is 8 points wide, which is too narrow for a finger.
- **G2:** `Document` and `DocumentView` have all of comparing, going between changes, and putting them back. The Linux app asks for `git/committed` once a project is open, and again after `git/changed` and reconnecting.
