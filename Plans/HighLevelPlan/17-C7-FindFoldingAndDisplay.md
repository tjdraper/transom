# C7. Find, folding, and display

**Phase C: The Mac app** · UI, 2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Find and replace** in the file, with regular expressions and in a selection only.
- **Invisible characters:** tabs, spaces, and returns, shown always, only in a selection, or never.
- **Display:** line numbers, wrapping, folding, the current line, indent guides, and a ruler.
- **Breadcrumbs:** a thin bar above each editor, below its tabs, with the file's path from the project's folder.
  - Clicking a folder or the file lists what's beside it, from the same data as the tree, and folders in the list open further. Choosing a file opens it.
  - It works for every file, on every runner, with no language server. A file in no project shows its whole path.
  - When there isn't room, the parts in the middle are shortened first, and the file's name last.
  - View > Breadcrumbs turns it off for every file, and is remembered. It's on by default.
  - It works from the keyboard and with VoiceOver. D3 adds the code the cursor is in.
- **View > Wrap Lines** turns wrapping on or off for every file, and is remembered after a relaunch. C13 shows the same choice in Settings.
- **Where settings are kept:** as files in one folder (§9), starting with these. Every later setting goes there too. For now that's the device's own folder, and C13 adds choosing another.
- **Huge and minified files** follow §6.

**Done when:** all of it works together, such as finding a match inside a fold on a wrapped line, and §6's targets hold with everything turned on.
