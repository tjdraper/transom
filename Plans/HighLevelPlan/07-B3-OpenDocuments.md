# B3. Open documents

**Phase B: The runner** · Engine, 3–4 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The runner's copy** of each open file, with its version, unsaved edits, encoding, and line endings.
- **Unsaved edits on disk,** in the runner's data folder and readable only by you, flushed to disk before each edit is answered ([spec](../../Protocol/spec.md) §9). Measure what that costs, on a Mac above all. A file can have them without being open in a tab.
- **Changes from other programs** follow §5: reload, merge, or report a conflict. Merging is by line, against the last version both sides shared.
- **Two connected devices with the same file open** see each other's edits as they're made. This is one person moving between devices, so there are no shared cursors.
- **A device that comes back with edits made while disconnected** is treated as a change from another program: merged when the lines differ, and a conflict when they don't. The latest never silently wins.
- **Saving** refuses when the file changed since the client's version (§5). It writes a temporary file and swaps it in, keeping the owner, group, permissions, access lists, extended attributes, and symlinks.
- **Saving in place** is used when a swap would do harm: for hard links, when the owner can't be kept, and for a file mounted by itself into a container, which would keep showing the old text. A recovery copy is written first. It's also a setting, since not every such mount can be detected.
- **Changing many files at once,** for Rename and Replace in Files (§5): check every file's version, then change all of them or none, and undo it as one step.
- **Encodings:** UTF-8 with or without a byte order mark, UTF-16, and Latin-1. A file saves in the encoding it was read in.

**Done when:** all of these have tests: unsaved edits survive killing the app, killing the runner, and opening the file on another device; two devices that edited the same file while apart lose nothing; no save loses another program's change; a save as root keeps the file's owner; and a file mounted by itself into a container shows the new text.
