# C10. First run, release, and updates

**Phase C: The Mac app** · Mixed, 2–3 sessions, installed build, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **First run:** turning on this computer's runner, the permissions macOS asks for, adding another runner, and opening a project.
- **Settings:** a proper Mac Settings window. Settings about how the app looks and behaves stay on the device. Settings about a project's tools stay on its runner.
- **The `transom` command** on the PATH, opening a file at a line and column, and waiting until it's closed with `--wait`, so it works as Git's editor.
- **Opening files from Finder** and by dropping them on the Dock icon, including a file in no project.
- **Where updates live:** the feeds are in `docs/`, served by GitHub Pages, and the downloads are attached to GitHub releases. The update signing key is made here, and never goes in the repository.
- **The runner's updates:** `transom update` on servers, from a signed feed, restarting the runner without losing unsaved edits.
- **Release:** Developer ID, notarization, Sparkle, and a zip made with `ditto`'s flags that leave out extended attributes.

**Done when:** a notarized build installs on a Mac that has never run Transom, runs its own runner, and updates itself, and a headless server updates its runner.
