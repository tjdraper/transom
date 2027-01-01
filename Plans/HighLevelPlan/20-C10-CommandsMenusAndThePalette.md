# C10. Commands, menus, shortcuts, and the command palette

**Phase C: The Mac app** · UI, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The one list of commands** (§9), kept where the Linux app can use it too, such as a JSON file that both apps read.
- **The menu bar** made from it: File, Edit, Selection, View, Go, Code, Debug, Window, and Help. Unavailable commands are dimmed.
- **The palette,** on ⌘P and ⇧⌘P, with fuzzy matching, recently used commands first, and each command's menu and shortcut shown.
- **PHPStorm's shortcuts** with §9's differences. Go through PHPStorm's macOS keymap once, and list here any command left without a shortcut.
- **⌘S saves the file being edited, and ⌥⌘S saves all** (§5), from C2.
- **Save As, on ⇧⌘S,** asks for a name and folder on the file's own runner. The tab then shows the new file, as in other Mac apps, and the old one stays as it was last saved. It never replaces a file without asking. The protocol has no message for this yet, so it's worked out here.
- **⌥R** types ® on a Mac, so the editor has to take it before the text system does.
- **The shortcut settings:** search by name or by pressing keys, change, add a second one, reset, and see conflicts. Only what was changed is written to the settings folder (§9), with Apple devices and Linux apart.

**Done when:** a test proves every command is in a menu and the palette, and no two share a shortcut in the same place.

---

## Progress

- [x] The one list, in `Commands/commands.json`, with a test that every command in it does something
- [x] The menu bar, the menus of a right click, and the status bar's, all made from it
- [x] The palette
- [x] PHPStorm's macOS keymap gone through, with its second shortcuts
- [x] The shortcut settings, in a Settings window of their own for now
- [x] Save As: in the protocol, the runner, and the Mac app
- [x] Tried in the app, in light and dark: the palette over the editor, ⌥R in the editor and the tree, changing, taking over, and adding shortcuts, and Save As to a new file and over one that's there
- [x] **Trying it for real:** all six parts, between two Macs. What came of it is below

**To fix, from trying it:**

- [x] **The tree stops hearing of changes in a folder.** When listing a folder is cancelled or refused, the runner stops watching it for that device, even for the tree that was following it. The Save As sheet lists the same folder as the tree, and cancels when it closes. Only a listing that asked to follow a folder, and found it gone or unreadable, may end that. Test it with a cancelled listing beside a followed one.
- [x] **Deleting what's already gone** shows an error and leaves it in the tree. The tree should list the folder again, and say nothing. The same goes for opening a file that's gone: its folder is listed again.
- [x] **The Save As sheet for another computer lists files too.** Clicking one fills in its name, to save over it. Replacing it is still asked about.
- [x] **New folders can be made in that sheet,** with a button.
- [x] **Renaming in the tree hides the text.** The name stays white, as on a highlighted row, in a white field. It needs the normal text color while it's edited, in light and dark.
- [x] **Block comments:**
  - A selection over several lines comments out all of those lines, with the opening mark at the first line's indentation, and the closing one after the last line's code. Within one line, it's exactly what's selected.
  - There's a space inside both marks, in every language, such as `/* … */`, `<!-- … -->`, `{# … #}`, and `{/* … */}`. With nothing selected, the cursor goes between two spaces.
  - Taking a comment off takes the spaces too, and works without them.
  - A line comment has the same spaces in languages that only have block comments, such as HTML.
- [x] **The shortcut settings record arrows and function keys wrongly.** macOS gives them another code there than menus use, so they don't show, conflicts are missed, and function keys come out alike. Test recording each of them.
- [x] **An outdated runner isn't always restarted** after the app is replaced. When the old copy had been deleted, macOS couldn't say what the runner was running, and it was taken for current. Now the kernel is asked for the running code's fingerprint, which is tested with the old copy moved, deleted, and replaced, and what was decided is logged where macOS keeps it. It worked in installed builds on two Macs, one of them the Mac where it had failed.
- [x] **“There's no such request.”** Say that the runner is too old, and offer to restart it on this Mac, or say to update it on another computer.

**To fix, from trying it again:**

- [x] **Typing a name in the Save As sheet for another computer doesn't filter its list.** Only typing after the folder's path does, and the sheet opens with the keyboard in the name. Typing there should narrow the files too, with fuzzy matching.
- [x] **A block comment around HTML in a Twig file gets HTML's marks,** where a line comment gets Twig's. Both should be `{# … #}`, so what's commented out isn't run.

## Commands without a shortcut

PHPStorm has none for these either, or they're Transom's own. Any can be given one in the settings.

- **Transom:** About Transom, and Show All
- **File:** Open Project in New Tab, Open Project in New Window, Close File Tabs to the Right, Close Project, Show in Finder, Open in Its Own App, Save a Copy, Delete Scratch File, and every choice of a language, indentation, line ending, and encoding
- **Edit:** Use Selection for Find, Select All Found, Replace and Find Next, Replace All, and the four options for finding
- **View:** Always Select Open File, Show Project Tab Bar, everything about how files look, and Zoom to Fit. The choices of a preview got theirs in C16
- **Go:** Show Lines from Last Commit
- **Code:** Indent Lines, since Tab does it
- **Window:** Pin File Tab, Split Right, Split Down, Move Project to New Window, Merge All Project Windows, Show Project's Window, Runners, and Bring All to Front

## Decisions

- **Shortcuts taken from PHPStorm's keymap here:** ⇧F6 beside ⌥R for Rename in the tree, F5 for Duplicate, ⌥F1 for Select File in Tree, ⇧F4 for Move File Tab to New Window, ⌃⌘= for a window's Zoom, and ⌃⇧/ as a second one for a block comment.
- **Left out of it:** ⌃← and ⌃→ for tabs, which are macOS's own for going between spaces, ⇧⌘/, which opens the Help menu, ⇧⌘A for Find Action, which is ⌘P here, and ⌫ alone for deleting a file, which is too easy to press.
- **A command can say the one place it works:** the editor, the tree, or what shows images, PDFs, and previews. Two can have the same shortcut in different ones of these, and anything else is a conflict. Since C16, it can also be for one language only, or for all but one.
- **An Option shortcut never types its character,** even where its command can't run. ⌥R does nothing in the editor until D4, and beeps.
- **The palette's matching is in the core,** and ranks as the runner's finding of files does. A command used lately gets a head start, and isn't always first: a whole name that's typed still wins. With nothing typed, the ones used lately are first.
- **The palette shows what can't run,** dimmed and after everything else, as the menus do. A choice in a menu inside another says what it's a choice of, such as “Line Endings: Windows (CRLF)”.
- **The commands used lately stay on the device,** and aren't in the settings folder.
- **Taking a shortcut from another command asks first,** and then the other one loses it. A conflict can still come from a file that was edited by hand, and is shown.
- **`shortcuts-apple.json`** in the settings folder has only the commands that were changed, each with all of its shortcuts. An empty list means none. The Linux app's is `shortcuts-linux.json`.
- **Save As moves the document,** and doesn't make another: its tabs, undo, and cursor go on in the new file, on every device that has it open. The file it had opens as it was last saved.
- **Save As never replaces a file that's open or has unsaved edits.** Its tab has to be closed first.
- **The Debug menu comes with E1,** since a menu with nothing in it helps nobody.

- **An outdated runner is restarted once** for each new copy of the app. If launchd starts the same old one again, it's left running. One that isn't from a copy of the app is left alone.
- **A block comment over several lines goes around all of their code,** and not around exactly what's selected, as PHPStorm's does. Every language's marks have a space inside them.
- **In the Save As sheet for another computer,** a name that's typed narrows the files and puts them first, and every folder stays below. Return saves under the name as it's typed, and uses a row only after an arrow has gone to it.

## Limits

- **New File, New Folder, and the tree's other commands** work only while the tree has the keyboard, so the palette dims them over the editor.
- **An app that takes a shortcut before Transom sees it,** such as one that switches windows with ⌥⇥, also takes it from the field that waits for keys.
- **Save As on another computer's runner** has a sheet of its own, tried here only with this Mac's runner behind it.

## For the slices that build on this

- **Any slice with a command:** add it to `Commands/commands.json`, and what it does to `Commands/CommandActions.swift`. The menus, the palette, and the shortcut settings follow. `Commands/README.md` has the fields.
- **C14:** `SettingsWindow` has one tab, for the shortcuts. `Settings` reads `shortcuts-apple.json` once, as it does `settings.json`.
- **D4:** give the command that renames a symbol ⌥R and ⇧F6 with `"where": "editor"`. The tree's Rename keeps them there.
- **E1:** add a menu with the ID `debug` between Code and Window, with its title.
- **F2:** the list, `Shortcut`, and `ShortcutSettings` are the Mac's so far, since they use AppKit's names for keys. `document/saveAs` needs nothing more.
- **G3:** a `linux` field for each command's shortcuts goes beside `apple`, and `Commands` goes in the Linux part of `Scripts/tested-code.sh`. `NameQuery`, in the core, finds the palette's commands.
