# C12. Quick open and project-wide search and replace

**Phase C: The Mac app** · UI, 1–2 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **Go to File** on ⇧⌘O, as in PHPStorm, taking `name:42` to go to a line, with recent files before you type.
- **Recent files** on ⌘E.
- **Find in Files** on ⇧⌘F, with B5's options, results grouped by file, and a preview you can edit in.
- **Replace in Files** on ⇧⌘R, choosing which matches to change. It saves the files it changes straight away, as PHPStorm's does, and is undone as one step (§5).
- **Results stay open** while you work through them, with shortcuts for the next and previous one.

**Done when:** you've edited real code in Transom for a day without going back to PHPStorm for editing itself, and opening a file by name and finding text across a project both feel instant on a project on another computer, over Tailscale.

---

## Progress

- [x] Go to File, with a line after the name, and recent files
- [x] Find in Files, in a panel below the editors, with a preview that can be edited
- [x] Replace in Files, with a check box for each match and file, saved at once, and undone as one step
- [x] Next and previous result, from the panel and from the editors
- [x] Tried in the app on a copy of a PHP project, in light and dark, with this Mac's runner and with one on a Linux computer across the local network: replacing in some files and not others, undoing it, editing in the preview, and a file that another program changed before it was replaced in. The files on disk were compared each time
- [ ] **Trying it for real:** a day of editing without PHPStorm, and searching a project on another computer over Tailscale

## Measured

In the app, in a Debug build, on a project of 1,570 files, from the request to the answer being shown:

| | The same Mac | A Linux computer on the local network |
| --- | --- | --- |
| Files by name | 4 to 8 ms, 74 ms for the first | 3 to 17 ms, 57 ms for the first |
| The first text results | 2 to 7 ms | 4 ms |
| All of about 560 matches | 59 to 67 ms | 86 ms |

A search for text starts 150 ms after the last key. One for a name starts at once.

## Decisions

- **The search panel is in the project's window,** below its editors, and stays until it's closed. Escape closes it from its fields and its list, and so does ⌘W anywhere in it. In the preview, Escape does what it does in any editor. What was found is still there when it's opened again. A file in a window of its own opens the search in the project's.
- **The preview is an editor like any other.** Commands such as Save, Find, and Undo work on it while it's the editor being used, and the status bar is about it.
- **Results stay with their text** as their files are edited. When a file changed while it wasn't open, the nearest line that says the same is taken for the match.
- **⌥⌘↓ and ⌥⌘↑ go through the results,** as in PHPStorm. In the panel, they move the preview, and in an editor, they open the file there. Return in the search field does the same as the first.
- **Text that's selected in an editor is what's looked for,** when it's on one line.
- **From the file tree, only the selected folder is searched,** or the one that a selected file is in, which fills in “Only in”. It stays there until it's changed. One that Git ignores turns on Include Ignored Files too, until a folder that isn't ignored is searched.
- **Replacing only makes what the list shows.** When a file has changed since the search, the runner refuses, and the app searches again. If every match is still the same, such as after an edit in the preview, it goes on. Otherwise nothing is replaced, and it says so.
- **What was unchecked stays so** when the same is searched for again.
- **Matches that were replaced leave the list,** so nothing is replaced twice when the new text has the old one in it.
- **Undoing in an editor** asks whether to undo a replacement in every file, or only in that one. Elsewhere in the window, ⌘Z undoes it everywhere. The runner refuses when any of the files has changed since.
- **In a replacement, `\U`, `\L`, `\u`, `\l`, and `\E` change case,** as in the find bar, which the protocol now says too.
- **Recent files are in the order they were looked at here,** and then as the runner has them. The one in front isn't listed, so ⌘E and Return go to the one before it.
- **`:42` alone** goes to that line of the file in front.
- **Return before there's an answer waits for it,** and opens the first file found.
- **Ignored files** are left out of both until a button is pressed.

## Commands without a shortcut

Replace Checked Results, Close Search Results, and Include Ignored Files.

## Limits

- A file looked at in the preview counts as opened recently to the runner, so it can be among the recent files after a relaunch.
- What was searched for isn't kept after a relaunch.
- An undone replacement can't be done again with ⇧⌘Z.
- A search stops at 10,000 matches, and says there are more. Replacing then replaces only those.
- VoiceOver wasn't listened to.

## For the slices that build on this

- **D3, D4:** `GroupReplacement` undoes a change to many files as one step, and asks in an editor. Rename needs the same, with `save` false. `SearchTable` and `SearchPreview` can list callers.
- **D5:** the problems list can go where the search panel does, in `ProjectWindowController`.
- **F2, F3:** `SearchResults`, `OffsetMap`, `SearchSettings`, `FileQuery`, and `FileFinder` draw nothing. `RunnerClient.search` is in TransomKit.
- **G3:** the C++ client needs `search/found`, and what `SearchResults` does.
