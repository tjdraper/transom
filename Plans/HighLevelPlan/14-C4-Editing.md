# C4. Editing

**Phase C: The Mac app** · UI, 3 sessions

References like §3 point to [00-Info.md](00-Info.md).

The view chosen in A2, made whole.

- **Editing:** several cursors, column selection, moving and duplicating lines, commenting, matching brackets and quotes, and indentation for each language.
- **EditorConfig:** all of its standard settings, with the nearest folder's winning (§8). Without one, tabs or spaces are detected from the file.
- **The system's text features:** dictation, accents by holding a key, text entry for every language, Services, and VoiceOver. Spelling, smart quotes, and autocorrect stay off in code.
- **Undo** that groups edits as people expect, kept for each file while it's open.

**Done when:** each editing command does what PHPStorm's does, side by side on the same file, text entry in Japanese and reading by VoiceOver both work, and §6's targets hold.

---

## Progress

- [x] Several cursors, column selection, line commands, comments, matching brackets and quotes, and indentation for each language, in the core
- [x] The commands, in new Selection and Code menus and in Edit, with PHPStorm's shortcuts
- [x] EditorConfig: read by the runner, followed as it changes, and applied to typing and saving
- [x] Tried in the app: line commands, several cursors, column dragging, scrolling while dragging, comments, accents by holding a key, Services, and saving with EditorConfig's encoding and line endings
- [x] Japanese, with macOS's own input method: composing, choosing from the list, and typing at two cursors at once
- [x] §6's typing target, with one cursor in 25,000 lines
- [x] Side by side with PHPStorm: 109 cases, each typed into both, with the text and the cursor compared. 102 end the same, and the rest are under Decisions
- [ ] **Trying it for real, needs you**
- [ ] **Listening to VoiceOver, needs you.** macOS's welcome to VoiceOver has to be gone through first. What it reads from gives the right text, place, and changes for each line
- [ ] Dictation hasn't been tried

## Measured

On an M4 Mac with a 60 Hz display, in a Release build, in a PHP file of 25,000 lines.

| | Median | Worst |
| --- | --- | --- |
| A key | 3.2 ms | 4.2 ms |
| A new line | 2.8 ms | 3.0 ms |
| A key, at 21 cursors | 7.0 ms | 8.5 ms |

- **21 cursors on screen go just past the 8.3 ms of a 120 Hz frame** at worst. The core's part is 2.5 ms, and the rest is drawing 21 rows.
- **A database dump with 1 MB on every line** took the core 43 ms for a key, since it laid out every line on screen again. It keeps more of them now, and takes 0.2 ms.
- **No line command takes the core more than 6.1 ms,** in any of A2's files.

## Decisions

- **Everything a key brings along is in the core,** so the Linux app types the same way. An app only says which command it is.
- **`module.json` has four more fields:** `indentWords`, for languages such as fish and Twig where nothing at a line's end starts a block, `hasTags`, `statementEnd`, for PHP, whose next line is further in until a statement ends, and `indentationMatters`, for Python and YAML, whose lines are never indented by themselves.
- **One command is one undo step,** at every cursor. A run of typing is one too, with the brackets it brought along, until the cursor moves or a new line starts.
- **What saving does to the text is undone with the edit before it,** so ⌘Z after ⌘S takes back what was typed.
- **EditorConfig applies on saving only to a file with unsaved edits.** Encodings and line endings are changed then too, but never to an encoding that can't hold the text.
- **An indentation or encoding chosen by hand** wins over EditorConfig until the file is closed.
- **`insert_final_newline = false` leaves the end of the file alone,** instead of taking a newline away.
- **Return in a YAML list starts the next item,** with its dash. After a key in an item, it lines up with the key instead, since another key is more likely, and on an item with nothing in it, it ends the list. Added later, in `Editing/YamlLists.cpp`.
- **A comment goes at the code's own indentation.** HTML in a Twig file gets Twig's comments, and what's between JSX tags gets `{/* */}`.
- **A line that's moved keeps its indentation,** also into and out of a block, as PHPStorm's does.
- **Saving never trims the end of a line inside a string,** since that would change its value. PHPStorm doesn't either.
- **Where Transom differs from PHPStorm on purpose:** a comment in an empty line is indented with the code, and not put in the first column. Enter between a CSS rule's braces puts the closing one on its own line. ⌘⏎ splits the line, which PHPStorm's keymap lists and which did nothing when tried. After taking back the last occurrence, typing goes on at the others. After a block comment is put around whole lines, the selection ends where it did. One over several lines goes around all of their code, and every comment with a closing mark has a space inside both marks (C10).
- **⌘⌫ deletes a line in the editor, and moves a file to the trash in the tree.** Its menu item shows it wherever it works at that moment.
- **Paste Without Indenting, on ⌥⇧⌘V,** for when pasted code should stay exactly as it was copied.

## Limits

- **A line's indentation goes by the lines above it,** and not by a formatter's rules or a project's code style.
- **`/**` doesn't fill in a function's parameters,** or a property's `@var`, which needs the language server.
- **Move Statement and Extend Selection,** PHPStorm's ⇧⌘↑ and ⌥↑, are left for later (§13). Move Line Up and Move Line Down are here, on ⌥⇧↑ and ⌥⇧↓.
- **Save All tidies only files that are open.** Others with unsaved edits are saved as they are.
- **`end_of_line = cr`** isn't supported.
- **Composing shows at one cursor,** and goes to the others once it's done.

## For the slices that build on this

- **C7:** `SelectionSpans` and `selectSpans` set several selections at once, as for every match. `EditorConfigSettings` can give the ruler `max_line_length`, once it has a method for it.
- **C10:** `Commands/EditingCommands.swift` has the editor's commands. `EditorShortcuts` lets one have the same shortcut as a command that works somewhere else.
- **F2:** `EditorMouse`, `EditorServices`, and the text input are AppKit's. Every command is a call to `DocumentView`.
- **G2:** the commands need only a call each, and `editorConfig/read` is in the protocol. `Linux/src/Protocol/TextChanges.cpp` joins changes one at a time, which is slow for commands that change thousands of lines. TransomKit's `ChangeComposition` does it in one pass.
