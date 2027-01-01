# C9. Change marks in the file tree

**Phase C: The Mac app** · Mixed, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **A dot to the right of a file's name:** blue for a file that's changed since the last commit, and green for one that's new to Git, as in the gutter (C8).
- **Every folder with one inside has a dot too,** open or closed. One with both kinds inside is blue.
- **The orange dot** goes on meaning unsaved, and both can show at once.
- **Ignored files, and folders in no repository,** have none.
- **The runner compares the whole project with the last commit,** as C8 does for one file:
  - It never runs Git, or anything a repository names, so it works in a project that hasn't been trusted.
  - It never polls. It looks again at what the watcher says has changed, and after a commit or a change of branch.
  - It's quick in a project with hundreds of thousands of ignored files, since it never looks in them. A file whose size and time are as Git's index has them isn't read.
  - What Git would convert as it checks a file out, such as line endings, isn't a change.
- **The protocol** gets a message for this, in the spec, the fixtures, and every client together.
- **Only while someone can see it:** with no app showing the project, the runner stops comparing, and catches up when one does (§7).

**Done when:** the dots are the same files as `git status` lists, after editing, committing elsewhere, and switching branches, on a scratch copy of a project with many ignored files, and an idle project uses no processor time.

---

## Progress

- [x] The comparison in the runner, tested against `git status` itself, step by step and after random changes, on a Mac and on Linux
- [x] `git/marked` in the spec, a fixture, the runner, and TransomKit. The Linux app's client passes over it until it has a tree (G2)
- [x] The dots in the Mac app
- [x] Checked by hand on a scratch repository: editing and saving, unsaved edits, a commit and a new branch from Git's own command, a deleted file, a selected row, a rename, and light and dark
- [x] Checked on a scratch copy of a project with 1,093 tracked files and 372,000 on disk
- [x] Tried in an installed build

## Measured

On an M4 Mac, with that copy: the first comparison takes 7 to 10 ms, and a dot changes about 70 ms after a file does, of which 50 ms is waiting for more changes. That takes 3 to 4 ms of processor time. Over 30 seconds with nothing changing, the runner used none that could be measured.

## Decisions

- **The marks go with the folders a tree follows.** The runner sends them without being asked, only for folders that are open in a tree, so a project with a great many new files costs no more to show. Nobody following any means nothing is compared.
- **Git's index is what files are compared with,** and the index with the last commit, as `git status` does. So a file that's staged one way and then put back is still marked.
- **A folder that a committed file is gone from is blue,** since the file has no row of its own.
- **A renamed file is new,** and the folder it left is blue.
- **Git LFS is understood without running it,** since what's committed names the file's own hash.
- **Each repository in a project has its own last commit.** A submodule at another commit is blue, and a repository that the one around it doesn't know is green.
- **The colors are the system's blue and green,** as the unsaved dot is its orange. Themes are for the editor. On a selected row the dot has a ring, since the selection can be the same color.
- **While files go on changing, comparing rests four times as long as it took,** so a huge file that's always being written doesn't keep a processor busy.

## Limits

- **A file that goes through a filter other than Git LFS,** or that has a `working-tree-encoding`, is marked once its size or time isn't the index's, even when only its time is.
- **A file that Git has in an ignored folder** is looked at only when something else in the project changes, since ignored folders aren't watched (§7).
- **A repository whose index is split,** which Git does only when told to, has no marks.
- **A submodule's `ignore` setting** isn't followed.

## For the slices that build on this

- **G2, F2, F3:** `git/marked` comes by itself after `folders/list` with `follow`, sometimes before the answer. What it says replaces what was known of the folder, and has to be kept for entries that are listed later.
