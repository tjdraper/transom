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
