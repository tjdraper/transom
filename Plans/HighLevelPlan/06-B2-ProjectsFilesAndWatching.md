# B2. Projects, files, and watching

**Phase B: The runner** · Engine, 2–3 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Projects:** adding, removing, and listing them, and browsing the runner's folders to choose one.
- **Files:** listing, reading, creating, renaming, moving, duplicating, and deleting. Deleting uses the system's trash where there is one.
- **Watching** with FSEvents on the Mac and inotify on Linux, only while a client is connected (§7).
- **Ignored folders** behave as §7 says, from `.gitignore` files at every level. inotify can skip them. FSEvents watches a whole project, so there the runner drops their events as early as it can.
- **The last commit's text** of a file, for the gutter. This works before a project is trusted, so it must never run anything the repository names: no hooks, filters, text converters, or file system monitor. Use a Go Git library, or Git's low-level commands with all of those turned off. Repositories can use SHA-1 or SHA-256, so test both, and choose a library that reads both.
- **Linux limits how many folders can be watched.** When the limit is reached, say so and name the setting to change. Never fail silently.
- **Catching up:** after a client reconnects, it learns what changed while it was away.
- **Odd cases to test:** symlinks, including loops, files that can't be read, names that differ only by case, and a Git checkout that changes thousands of files at once.

**Done when:** a change made by another program reaches a connected client in under 200 ms, and a project with hundreds of thousands of ignored files opens without delay and stays idle through a package install. A repository set up to run a command through each of Git's settings runs nothing.

---

## Progress

- [x] Projects, kept across restarts, and heard of by every client
- [x] Listing, creating, moving, duplicating, deleting, and reading files
- [x] Watching, on both, with Linux's limits named
- [x] Ignored folders, from every level of `.gitignore`
- [x] The last commit's text, in SHA-1 and SHA-256 repositories, running nothing
- [x] Catching up after being away
- [x] Checked by hand on a copy of a project with 372,000 files on a Mac, and on a made-up one with 300,000 on Linux

## Measured

| | Mac | Linux |
| --- | --- | --- |
| Opening the large project | 10 ms | 4 ms |
| A change reaching the client | 55 ms at worst | 51 ms at worst |
| The same during a package install | 95 ms at worst | 51 ms at worst |
| The runner's CPU during the install | 0.8 s of 12 s, for 64,000 files | 0.01 s of 2 s, for 100,000 files |

## Decisions

- **go-git reads the objects, and Git is never run.** The packages that read repositories import nothing that can start a program or reach the network, and a test fails if that changes. go-git 6 is a beta, and is used because version 5 can't read both SHA-1 and SHA-256.
- **Transom finds the last commit itself,** since go-git can't read the newer `reftable` format. It also has its own `.gitignore` matching, line endings, and `.gitattributes`, all tested against what Git itself answers.
- **On the Mac, FSEvents watches each open project and kqueue each followed folder.** FSEvents always takes in everything below a folder, which is wrong for an expanded `node_modules`.
- **On Linux, a project that reaches the limit gives back all its watches,** so followed folders, and other programs, still get theirs. The project then has `notWatched`, which the spec now allows.
- **A folder's revision is a hash of what's listed.** Catching up needs nothing kept, and works after the runner restarts.
- **A change to a file waits until macOS has let the runner in.** Otherwise a delete that was refused could still happen, once someone answered macOS.
- **A Linux computer has a trash when it has a desktop,** or already has one. A server has none, since nobody would empty it.
- **`git/committed` has a new state, `unavailable`,** for a repository that can't be read.

## Limits

- A change to the user's own Git excludes is noticed only when a folder is listed again. `includeIf` in Git's settings isn't read.
- On a network disk, changes made by another computer aren't noticed, since neither system reports them.
- Linux hears of a write when the file is closed, so a file that's kept open isn't noticed until then.

## For the slices that build on this

- **B3:** `watching.Tree` already reports `InFolder` for a change to a file's text, and `Below` when there were too many to name. Only `RulesChanged` has a use yet, in `connections/watching.go`. An open file in an ignored folder needs `Watcher.Folder`, which doesn't report a change to a file's text yet. `textencoding.Decode` reads every encoding but writes none. `projects/open` always answers with no unsaved files, and `files/move`, `files/create`, and `projects/remove` don't look for any.
- **C12:** go-git and what it needs have Apache and BSD licenses, whose notices have to come with the download.
