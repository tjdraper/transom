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

---

## Progress

- [x] Opening, editing, and closing, with every device that has the file open hearing of each change
- [x] Merging by line, with conflicts kept until someone settles them
- [x] Unsaved edits on disk, flushed before each edit is answered
- [x] Changes from other programs, renames included
- [x] Saving, by swapping and in place
- [x] Changing many files at once, and undoing it
- [x] The encodings
- [x] 13 of the protocol's exchanges, played against the real runner
- [x] Random stories in which two devices and another program write to one file while connections drop, apps are killed, and the runner is killed. No word is ever lost
- [x] Checked by hand on a Mac and on Linux: a file mounted by itself into a Docker container, and killing the runner with unsaved edits

## Measured

| | Mac | Linux |
| --- | --- | --- |
| An edit, flushed to disk | 4 ms | 2 ms |
| The same in a 10 MB file | 8 ms | 6 ms |
| The first edit of a 10 MB file, which writes all of it | 77 ms | 140 ms |
| Opening a 20 KB file | 1 ms | 1 ms |
| Opening a 10 MB file | 18 ms | 42 ms |
| Saving a 20 KB file | 14 ms | 36 ms |

## Decisions

- **Unsaved edits are in one journal,** `documents.journal` in the data folder. Each record is there whole or not at all, so a change to many files is one record. It's written afresh once most of it is out of date. A damaged one is copied aside, never thrown away.
- **Reading the journal does the same operations again** that were done in memory, so the two can't come to differ.
- **A file with nothing unsaved has only its ID, version, and hash kept,** and its text is dropped from memory once nobody has it open.
- **Neighboring conflicts are joined into one,** which is easier to settle.
- **A save swaps the two files and then looks at the old one,** so a change made at the last moment is noticed, and the swap is undone. The old file is kept open for a moment longer, and what a program writes to it late is merged into the document.
- **A save in place that's cut off is finished by the next runner,** but only when every byte in the file is an old one or a new one. Anything else is another program's text, and is left alone.
- **Docker and Podman are asked which files are mounted by themselves,** over their own sockets, at each save.
- **The setting for saving in place** is `saveInPlace`, a list of folders, in `settings.json` in the runner's data folder. It has no interface until D2.
- **A renamed file is told from a backup by its name.** Some programs rename the old file to `notes.txt~` and write a new `notes.txt`, which is then the document's.
- **A bug in all three clients is fixed:** one that was giving its text back ignored a change, and with it a conflict's other text, which is sent only once. Exchange 27 shows it.

## Limits

- On Linux, a file that another program moves to a different folder isn't followed, since the system can't say where it went. Its unsaved edits stay at the old path.
- A file over 256 MiB isn't opened, until C5.
- The last 1,000 versions of a file are kept, up to 16 MiB of changes. A device that was away for longer gives its text back, and is merged from that.
- When Linux's limit on watching is reached, an open file's changes are noticed only when it's opened or saved. Only the log says so for a file outside a project.

## For the slices that build on this

- **B4:** `documents.Store.NewClient` takes the device's name, which others see beside its changes and conflicts. Every client on the Unix socket has the computer's name.
- **B5:** search has to read unsaved edits from `documents.Store`, which doesn't give out texts yet. `files.RevisionOf` is the `revision` that `documents/changeTogether` compares.
- **C9:** two conflicts can cover the same lines, one with the file and one with a device. Use the File's has to settle them one at a time.
- **D2:** move `saveInPlace` to its own settings.
