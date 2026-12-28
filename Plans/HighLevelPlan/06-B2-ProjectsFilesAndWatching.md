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
