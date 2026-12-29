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
