# C7. Find, folding, and display

**Phase C: The Mac app** · UI, 2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Find and replace** in the file, with regular expressions and in a selection only.
- **Invisible characters:** tabs, spaces, and returns, shown always, only in a selection, or never.
- **Display:** line numbers, wrapping, folding, the current line, indent guides, and a ruler.
- **Breadcrumbs:** a thin bar above each editor, below its tabs, with the file's path from the project's folder.
  - Clicking a folder or the file lists what's beside it, from the same data as the tree, and folders in the list open further. Choosing a file opens it.
  - It works for every file, on every runner, with no language server. A file in no project shows its whole path.
  - When there isn't room, folders at the start of the path give way to a … button, whose menu lists them from the nearest one up, each opening onto what's in it. Names are never shortened, apart from a file's own that doesn't fit by itself.
  - View > Breadcrumbs turns it off for every file, and is remembered. It's on by default.
  - It works from the keyboard and with VoiceOver. D3 adds the code the cursor is in.
- **View > Wrap Lines** turns wrapping on or off for every file, and is remembered after a relaunch. C14 shows the same choice in Settings.
- **Where settings are kept:** as files in one folder (§9), starting with these. Every later setting goes there too. For now that's the device's own folder, and C14 adds choosing another.
- **Huge and minified files** follow §6.

**Done when:** all of it works together, such as finding a match inside a fold on a wrapped line, and §6's targets hold with everything turned on.

---

## Progress

- [x] Find and replace, with regular expressions, whole words, case, and in a selection only
- [x] Folding, from the gutter, the text, and the keyboard
- [x] Wrapping, line numbers, the current line, indent guides, the ruler, and tabs, spaces, and returns
- [x] Breadcrumbs, with lists that open further
- [x] Settings kept in a file
- [x] Tried in the app, in light and dark: a match inside a fold on a wrapped line, 125,000 replaced at once in a 92 MB file, groups in a replacement, undoing and saving, three splits, and a relaunch
- [x] What VoiceOver is given: the names and kinds of the breadcrumbs and the find bar's parts. Listening to it waits for C4's step

## Measured

On an M4 Mac, in a Debug build, whose core is optimized too. The time is the main thread's, drawing included, with everything on: wrapping, all invisible characters, guides, the ruler, folding arrows, and every match marked.

| | PHP, 25,000 lines | A log, 1,000,000 lines, 92 MB | Minified, 5 MB in one line |
| --- | --- | --- | --- |
| A key, median and worst | 1.2 ms, 1.7 ms | 0.3 ms, 0.4 ms | 0.2 ms, 0.2 ms |
| A key with everything folded | 1.0 ms, 1.0 ms | 0.2 ms, 0.2 ms | 0.2 ms, 0.2 ms |
| A frame of scrolling | 0.6 ms, 1.0 ms | 0.5 ms, 0.6 ms | 0.1 ms, 0.1 ms |

- **Finding text** takes 1 ms in the PHP file and 60 ms in the log, on another thread. Folding all of the PHP file takes 28 ms.
- **Turning wrapping on** takes 15 ms for the log.
- **Replacing 125,000 matches** holds up the app for about 2 s. 19,000 in PHP take the core 0.2 s, and undoing them 0.5 s.

## Decisions

- **RE2 finds text,** kept in `RE2/`. It takes the same patterns as the runner's search, which is Go's, and no pattern can make it take forever. It has no lookahead, lookbehind, or backreferences.
- **Searching and folding are in the core,** so the Linux app finds and folds the same things.
- **A line ends the same way in every file:** `$` comes before a Windows line ending, and `\n` finds one. What's put in has the file's own line endings.
- **In a replacement,** `$1`, `${name}`, `\n`, `\t`, and `\U`, `\L`, `\u`, `\l`, and `\E` mean what they do in PHPStorm. A `$` that names no group is only a dollar sign, so `$this` can be typed as it is. C12's Replace in Files should do the same.
- **What's found stays with its text while typing.** For plain text, only the lines that were typed in are looked at again. A regular expression goes through the text again on another thread, and less often when that takes long.
- **The search is shared with other Mac apps** when it isn't a regular expression, as Mac apps do. Each file starts from what was last looked for.
- **Folding hides lines, and leaves a block's last line showing,** as C3's `folds.scm` files say. PHPStorm puts both ends on one line.
- **A folded line is one line** to the commands for lines: deleting, moving, duplicating, copying, indenting, and commenting it do the same to what's folded into it.
- **Anything that puts the cursor in a fold opens it,** apart from the arrow keys, which go past it. A change from another program inside one leaves it folded.
- **What's folded comes back** with the tab, after a relaunch, unless the code there has changed.
- **Wrapped rows start where their line's code does.**
- **At first,** invisible characters show in a selection, the ruler is at column 120, and lines aren't wrapped. Everything else is on. An `.editorconfig`'s `max_line_length` moves the ruler, or takes it away.
- **Settings are in `Transom/Settings/settings.json`** in Application Support. It has only what was changed. Names this version doesn't know are kept, and a file that isn't valid JSON is left as it is, and said to be so.
- **Shortcuts are PHPStorm's:** ⌘F, ⌘R, ⌘G, and ⇧⌘G, and ⌘- and ⌘= to fold and unfold, with ⌥ for everything inside, and ⇧ for the whole file. Go to Breadcrumbs is ⌃⌘↑, since ⌘↑ goes to the start of the text on a Mac.

## Limits

- **At most 1,000,000 matches** are found at once, and replaced at once.
- **A match longer than 1 MB** can be missed in a file over 64 MB.
- **A file with a line over 32 MB** isn't wrapped.
- **Only files with highlighting can be folded.** Plain text, and files too large to highlight, can't.
- **The field for what to find has one line.** A regular expression's `\n` finds text across several.

## For the slices that build on this

- **C8:** `FoldMarks.gutterWidth` is the arrows' part of the gutter. Change marks need room of their own beside it.
- **C11:** folds move with a change from elsewhere when it's sent as the lines that changed. One that replaces a fold's edge opens it.
- **C13:** `EditorTheme` has a color each for the current line, guides, invisible characters, matches, and the part that's searched.
- **C14:** `Settings` reads its file once. Watching the folder, and choosing another, go there, and `DisplaySettings` has all there is so far. Always Select Open File is from before this, and still in the system's preferences.
- **D3:** `BreadcrumbBar` shows a list of `Breadcrumb`s, which the code's symbols can be added to.
- **F2, F3:** there's no pointer to show the folding arrows with, so they always show there.
- **G2:** `DocumentView` has all of folding and finding, and `Fragment` says what to draw for a fold and the guides. The Linux app reads and writes the same names in `settings.json`.
