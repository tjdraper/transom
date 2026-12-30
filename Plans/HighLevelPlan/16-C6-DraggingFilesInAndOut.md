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

- **Files and folders dropped on a folder are copied there,** on whichever computer the project is on. One dropped on a file goes in its folder, as in the tree's own dragging. Dropped on an editor or its tabs, they aren't copied, and nothing happens until C13 opens files from Finder.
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
