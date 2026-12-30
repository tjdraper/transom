# C5. Very large files

**Phase C: The Mac app** · Engine, 2 sessions

References like §3 point to [00-Info.md](00-Info.md).

A file that Sublime Text can open and edit, Transom can too (§6). The editor's own text is ready for that. The app's connection to the runner, the runner, and what both keep on disk each copy the whole file for an edit, which is why files over 256 MB are refused until now.

- **Measure first,** at 100 MB, 250 MB, 1 GB, and 4 GB: the memory of the app and the runner, and how long it takes to open, to answer an edit, to put it on both disks, and to save. Compare opening and editing with Sublime Text on the same Mac. Record it here, before and after.
- **The runner's documents and TransomKit's** keep their text so that an edit shares everything it doesn't touch, as the core's `Rope` does. That goes for the versions a client can still ask for, too.
- **Unsaved edits on both disks** are what changed, from a text that's written once, or that the file itself still has.
- **Everything that reads the whole text at each edit** is found and stopped: comparing, hashing, checking boundaries, and counting lines.
- **Merging, saving, and noticing a change on disk** may read the whole file, once each, and never hold up typing.
- **No fixed limit.** The 256 MB one goes, from opening, uploading, and the spec.
- **Opening one over 250 MB asks first,** with its size: Open, or Cancel. It isn't asked again for a file that comes back with its window.
- **The ceiling is memory.** The runner and the app each know how much their own computer has, and refuse only what wouldn't leave enough for everything else. The message has the file's size, which computer it is, and the most it can take, with no Try Again.
- **Opening shows how far it has come,** and can be stopped. What has arrived can be read meanwhile.
- **The end of what has arrived says that more is coming.** Now the text just stops there, as if the file did. The rows still to come show as loading, and the status bar shows the progress wherever you've scrolled to.
- **The scroll bar holds still while a file loads.** Now it jumps and changes size with each piece. It has its final size from the start, since `document/open` already answers with the file's `size` and `lines`, which TransomKit doesn't read `lines` from yet. The view leaves room for every line, and pieces fill in without moving what's on screen.
- **Scrolling past what has arrived asks for that part next,** which `document/read` allows, so going to the end of a large file doesn't wait for all of it.
- **Sizes past 4 GB** are checked for in every place that counts with 32 bits, such as a line's length in the core. One that can't be made to fit is refused before opening, and never cut short.
- **The Linux client's protocol code** gets the same, checked by the shared fixtures.
- **Tests:** the random ones that lose connections, kill either side, and compare every byte (B3, C1) run against the new storage, and at a large size too.

**Done when:** a 1 GB file opens from this Mac's runner and from another computer's, the scroll bar never moves by itself while it loads, it's always clear that more is coming, typing in it meets §6's targets, an edit in it costs no more memory or disk than in a small file, killing the app or the runner halfway loses nothing, and saving it gives back every other byte as it was.

---

## Progress

- [x] The runner's, TransomKit's, and the Linux client's texts share everything an edit doesn't touch
- [x] Unsaved edits on both disks are only what changed
- [x] Merging, saving, and changes on disk read the whole text at most once each, apart from typing
- [x] The lines still to come, the progress, and stopping
- [x] A scroll bar that holds still, and scrolling to what hasn't arrived
- [x] Asking first, and refusing with the numbers
- [x] The random stories, with the new storage and with a large text
- [x] Checked by hand in the app: 1 GB and 4.4 GB files edited and saved, with every other byte as it was. The app and the runner killed with edits on their way, and with the runner gone. A 1 GB file from a Linux runner over the network

## Measured

On an M4 Mac with 16 GB of memory, in a Release build, with logs of about 110 bytes a line. "Before" is the end of C4, which refused more than 256 MB.

| | 100 MB | 250 MB | 1 GB | 4.4 GB |
| --- | --- | --- | --- | --- |
| Opening, before | 1.5 s | 4.2 s | | |
| Opening, after | 0.24 s | 0.57 s | 2.4 s | 10.7 s |
| Opening, in Sublime Text | under 0.5 s | about 2 s | about 10 s | about 50 s |
| The app's memory, before | 678 MB | 1,575 MB | | |
| The app's memory, after | 184 MB | 376 MB | 1.3 GB | 4.8 GB |
| Sublime Text's memory | 293 MB | 489 MB | 1.6 GB | 6.4 GB |
| The runner's memory after 21 edits, before | 3.5 GB | 9.0 GB | | |
| The runner's memory after 21 edits, after | 207 MB | 498 MB | 1.2 GB | 4.5 GB |
| The first edit answered, before | 680 ms | 1,314 ms | | |
| The first edit answered, after | 9 ms | 9 ms | 9 ms | 9 ms |
| Later edits answered, before | 19 ms | 90 ms | | |
| Later edits answered, after | 4 ms | 4 ms | 4 ms | 4 ms |
| Saving, before | 102 ms | 369 ms | | |
| Saving, after | 41 ms | 86 ms | 348 ms | 2.8 s |

- **Sublime Text's opening** is how long it kept working, less the 1.5 s it takes to start with a small file.
- **A key takes 0.26 ms of the main thread, and 0.35 ms at worst,** anywhere in the 1 GB file, with everything it draws. A frame of scrolling takes 0.2 ms. That was timed in a test of a Debug build, whose core is optimized too.
- **The first edit takes 0.5 s for 1 GB** when the file is on another disk than the runner's data folder, since its text can't be cloned there.
- **From a Linux runner over the network,** 1 GB opened in 10.4 s. That went through an SSH tunnel to its socket, and not a pairing.
- **A change on disk** to one line of a 250 MB file with unsaved edits is merged in 0.2 s. One to every line takes 1.6 s, and 1.8 GB of the runner's memory while it does.

## Decisions

- **The app holds a text once.** TransomKit uses the core's `Rope`, so the text shared with the runner, the one with what was typed, and the editor's are the same one.
- **An edit to a text over 1 MB is answered once the runner has a copy of that text,** in `texts` in its data folder. On the same disk that's a clone, which takes no time and no room. The copy is used until the file is closed, and the journal has only which parts of it the texts are, and what was typed.
- **The app writes a large text to its own disk only when there's no connection,** apart from what was typed. While there is one, the runner has the text on its disk before it answers an edit, so the app's record only says which version its edits were made to. If neither has that text any more, the edits stay on disk, and the status bar says so.
- **The hash of a large text isn't worked out** when it's closed or saved. Its version lasts as long as the file's revision does.
- **A quarter of a computer's memory is left for everything else,** and at least 512 MB and at most 4 GB. The runner counts a file twice for an app on its own computer. A file under 1 MB is never refused.
- **The runner collects garbage sooner while it holds large texts,** so it never has more than about 256 MB of it.
- **What's on screen is asked for by its line.** The client waits for that piece before it asks for more, and then goes on from there.
- **Stop closes the tab.** A tab with half a file would only have to explain itself.
- **An `.editorconfig`'s rules for a large file are looked up apart from typing** when it's saved. If someone types meanwhile, that's done again.
- **Comparing large texts** goes 100,000 lines at a time. A line that moved further than that counts as replaced, which is right, and only less exact.

## Limits

- **Search leaves out files over 256 MB,** since it reads all of one at once.
- **Unsaved edits keep a file in the runner's memory,** open or not.
- **Going to the end of a line of 1 GB** takes 0.8 s the first time.
- **A change on disk to every line** of a file takes several times the file's size in memory while it's merged.

## For the slices that build on this

- **C7:** wrapping lines keeps 24 bytes for each line, for each editor. Unwrapped lines keep nothing. While a file arrives, wrapped rows are an estimate, so the scroll bar can move.
- **F2, F3:** iOS gives an app less memory than the device has, so `LargeFiles` has to ask how much.
- **G1, G2:** `OpenDocument::want` says which line is on screen, and `Fragment::isCut` where text is still to come. The app has to keep edits on disk as TransomKit's `KeptEdits` does, with a `size` in place of a `hash`.
