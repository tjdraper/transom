# C6. Dragging files in and out

**Phase C: The Mac app** · Mixed, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

Files and folders go between the tree and Finder, or any other app that takes files, whichever computer the project is on. Until now, only a project on this Mac offers its files to other apps, and the tree takes nothing from outside.

**Out of the tree:**

- **From this Mac's runner,** the file itself is offered. Check it by hand first, with files and folders, in Finder and in other apps.
- **From another computer's,** macOS is promised the files, and the app fetches them with `files/read` once they're dropped. An app that takes only files that already exist can't take these.
- **It's always a copy,** and the project's files stay where they are.
- **What's copied is the file on disk,** byte for byte, without unsaved edits, as when dragging one from Finder. A file that changes while it's copied is started again, never mixed from two.
- **A folder** comes with everything in it, ignored files included. Links are copied as links.
- **A name from the runner never leads outside the folder that was dropped on,** whatever it holds.

**Into the tree:**

- **Files and folders dropped on a folder are copied there,** on whichever computer the project is on. One dropped on a file goes in its folder, as in the tree's own dragging. Dropped on an editor or its tabs, they aren't copied, and nothing happens until C15 opens files from Finder.
- **This needs a request that sends a file's bytes,** in pieces, to the spec, the fixtures, and every client. The runner writes them beside the destination, and puts the file in place only when all of it has arrived, so half a file is never seen in a project.
- **Nothing is replaced without asking:** Replace, Keep Both, or Skip, and one answer can count for the rest. A file with unsaved edits is never replaced.
- **Undo** moves what was added to the trash, as long as it hasn't changed since. What was replaced goes to the trash too, so undo can put it back.

**Both ways:**

- **Progress** shows for whatever takes more than a moment, with a way to cancel. Cancelling leaves no partial file behind, and keeps the files that are done.
- **A lost connection** stops it, and says which files didn't make it.
- **No limit on size.** A large file never has to fit in memory, in the app or in the runner. Opening files and typing go on as quickly as before.
- **Commands do the same without a mouse:** Copy and Paste in the tree, and Save a Copy…, from the shared list.
- **Tests** cover names that try to leave the folder, files that change halfway, connections lost halfway, and a destination that's taken, comparing every byte.

**Done when:** a file, a folder, and a 1 GB file go each way between Finder and a project on this Mac, and one on another computer, with every byte the same, and cancelling or losing the connection halfway leaves nothing half-written.

---

## Progress

- [x] `files/look`, `files/send`, `files/put`, and `files/undoAdding` in the spec, the fixtures, and the runner. TransomKit has what the app uses, and the Linux client plays the fixtures
- [x] Dragging out: the file itself from this Mac's runner, and a promise from another's
- [x] Dragging in, to a folder, and from one project's tree to another's
- [x] Copy, Paste, and Save a Copy…
- [x] Replace, Keep Both, or Skip, and undo
- [x] Progress in the status bar, stopping, and asking before quitting or closing the project halfway
- [x] Tests for names that try to leave the folder, files that change halfway, lost connections, stopping, and places that are taken
- [x] Tried with Finder, with a project on this Mac and one on a Linux computer: files, folders, and links each way, a 1 GB file each way, and 8 GB ones that were stopped or lost their connection. Every byte was compared
- [ ] Tried with a paired runner. The Linux one was reached through an SSH tunnel to its socket
- [ ] Files promised by other apps, such as a photo or an attachment, dropped on the tree. Built, and not tried

## Measured

On an M4 Mac, in a Release build. Another computer is a Linux one, through an SSH tunnel.

| | 1 GB file | 3,000 small files in 200 folders |
| --- | --- | --- |
| Into a project on this Mac | 9.7 s | 0.5 s |
| Out of one, with Save a Copy… | 4.6 s | 0.3 s |
| Into a project on another computer | 22.4 s | 2.5 s |
| Out of one | 17.8 s | 0.6 s |

After all of these, the app had 119 MB of memory, and the runners 33 MB and 11 MB.

## Decisions

- **Copying has a connection of its own,** so a large file never holds up what's typed or opened. Closing it is how copying stops, and the runner deletes what was half-sent.
- **One set of rules for every direction.** `FileCopier` copies between two `CopyEnd`s, each of them this Mac's disk or a runner's. That's how one project's files can be dragged to another's.
- **Copies within one runner** are made by the runner, on its own disk. Each takes no longer than the disk does, and can't be stopped halfway.
- **A folder is put in place file by file,** so stopping keeps the ones that are done.
- **Replacing goes by the revision the person was asked about.** If something else is there by then, they're asked again.
- **Without a trash,** a file can be replaced for good after a warning, and a folder can't. A copy that stopped halfway would leave neither.
- **The runner remembers what was copied together,** for the last 20 times, until it stops. Undo asks it to take that back, and it leaves whatever has changed. There's no redo.
- **What's being written is called `.transom-` and 10 letters,** and the tree and searches leave it out. The runner keeps a note of each, and deletes what a killed one left.
- **A copy keeps the bytes, the time it was changed, whether it can be run, and links.** It doesn't keep tags, other extended attributes, or macOS's mark for a downloaded file.
- **Option copies** instead of moving, when dragging within one tree.

## Limits

- **Copy from another computer's project pastes only in Transom.** Finder can only paste files that already exist, so use Save a Copy… for those.
- **A folder with more than about 100,000 things directly in it** can't be copied, since its listing doesn't fit in one message.
- **A dragged promise says nothing in Finder about how far it's come.** Transom's status bar does.

## For the slices that build on this

- **F2, F3:** `CopyEnd`, `FileCopier`, and `CopySurvey` have no interface in them. Only `MacFiles`' trash and staging folder are the Mac's own.
- **G2:** the client copies as §8 of the spec says, over a connection of its own, and has to check every name.
