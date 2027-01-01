# C17. Automatic saving

**Phase C: The Mac app** · Mixed, 1 session, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **A setting, off by default** (§5), in Settings > Editor and the View menu. It can be shared or only on one device, as any other (C14).
- **When it saves:** on leaving a file, by going to another tab, window, or app, and after a short pause in typing. The timer runs only while there's something to save.
- **When it doesn't:**
  - While the file has a conflict, or was deleted by another program. The bar over the editor stays until someone chooses, as now (C11).
  - Based on an old version of the file. The runner refuses that already (§5), and the change is merged or shown first.
  - While text is being composed, such as in Japanese.
  - Files that Rename, Move, or an undo left unsaved, and that aren't open. Those wait for ⌘S or ⌥⌘S.
- **What it does to the text:** what `.editorconfig` asks for on saving, except that a save after a pause leaves the lines with cursors alone. It never takes away a space that was just typed, or moves a cursor.
- **Undo** goes back past it, as past any other save.
- **When it fails,** such as on a full disk, the file stays unsaved and says so once, and doesn't ask again at every pause.
- **Fixers never run on it** (D5).

**Done when:** tests compare the file's text before and after, byte for byte, for each way it saves and each reason it doesn't, and you've worked a while with it on.

---

## Progress

- [x] The core's part: what a save leaves alone after a pause, and while there's something to redo
- [x] `ifPresent` in the spec, a fixture, the runner, and TransomKit
- [x] Saving after a pause, and on going to another tab, window, or app, closing, and quitting, with tests that compare the file byte for byte
- [x] The setting, in Settings > Editor and the View menu
- [x] Tried by hand in a scratch copy of the app: a pause, another tab, another app, undo and redo, a deleted file, a conflict, a file that can't be written, closing, and quitting
- [x] Fixed on the way: selecting a line whose last character is its only one outside ASCII read past the end of its text, and a Debug build crashed
- [ ] **Needs you:** working a while with it on

## Decisions

- **The pause is 1 second.**
- **Going to another window or app leaves the lines with cursors alone too,** as a pause does, since the cursor is still there on coming back. Going to another tab, or closing it, does all that saving does.
- **No final newline is added on a line with a cursor,** until the tab is left. Line endings are converted on every line, since that moves nothing.
- **While there's something to redo, the text is saved as it is.** Any change would throw away the redo.
- **A deleted file is never made again, even when the app hasn't heard yet.** `documents/save` takes `ifPresent`, and the runner looks just before writing.
- **A failed save is tried again after the next change,** and only says so again once a save has worked, or when it fails for another reason.
- **Only what's changed on this Mac starts the pause.** Edits that were already there, such as from another device, are saved when the file is left.
- **A file over 32 MB isn't saved after a pause,** since saving writes all of it (§6). It's saved on going elsewhere.
- **A file that a command waits for,** such as a commit's message, is saved without the question when it's closed.
- **Quitting waits up to 3 seconds** for the last saves. What isn't saved by then stays as unsaved edits.

## Limits

- **A runner from before this slice** ignores `ifPresent`, so a file deleted a moment before a save could be made again. This Mac's own is updated with the app.

## For the slices that build on this

- **D4:** Files that Rename leaves unsaved, and that are open, are saved when they're left.
- **D5:** An automatic save is one whose `SaveReason` isn't `Asked`. Fixers go only with that one.
- **F2, F3, G3:** The core's `prepareToSave` takes a `SaveReason`, which has the rules for the text. Each app decides when, as `AutomaticSaving` does, and sends `ifPresent`.
- **G3:** The C++ client doesn't send `ifPresent` yet. `36-saving-a-file-that-was-just-deleted.json` has it.
