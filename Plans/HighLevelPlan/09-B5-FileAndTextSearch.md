# B5. File and text search

**Phase B: The runner** · Engine, 1 session

References like §3 point to [00-Info.md](00-Info.md).

- **Finding files by name,** with fuzzy matching on parts of the path, and recent files first.
- **Finding text** with plain text, whole words, matching case, and regular expressions, and with folders and patterns to include or leave out.
- **Results arrive as they're found,** and stop when the search is cancelled.
- **Unsaved edits are searched too,** in place of the file on disk.
- **Ignored folders** are left out unless included (§7).
- **Replacing across files** returns a preview first, then applies through B3, so it can't overwrite a change you haven't seen.
- **Compare bundling ripgrep with searching in Go** on your largest project, and record which was chosen and why.

**Done when:** file names match within one frame of typing on the largest project here, and the first text results show in under 100 ms.
