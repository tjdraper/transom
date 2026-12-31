# C15. Opening files from outside Transom

**Phase C: The Mac app** · Mixed, 1–2 sessions, installed build

References like §3 point to [00-Info.md](00-Info.md).

- **The `transom` command** on the PATH, opening a file at a line and column, and waiting until it's closed with `--wait`, so it works as Git's editor.
- **Opening files and folders from Finder,** by dropping them on the Dock icon, or on an editor or its tabs, and with ⌘O, including a file in no project. A folder opens as a project.
  - A file in an open project opens as a tab there, even when another project is in front.
  - Any other file opens in a window with no tree, like C2's file windows but belonging to no project. It's never mixed in with a project's tabs.
  - More of those follow "Prefer tabs when opening documents" in System Settings: tabs in that window, or a window each.
  - A file from a project that isn't open opens the same way, with a command to open its project.
  - ⌘S, ⌥⌘S, and the unsaved count work there too.

**Done when:** Git uses Transom as its editor, and a file opened from Finder, the Dock, ⌘O, or the `transom` command goes to the right window, whether its project is open, closed, or there isn't one.
