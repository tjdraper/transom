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
