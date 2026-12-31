# C18. First run, release, and updates

**Phase C: The Mac app** · Mixed, 2 sessions, installed build, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **First run:** turning on this computer's runner, the permissions macOS asks for, choosing the settings folder (C14), adding another runner, and opening a project.
- **Release:** Developer ID, notarization, Sparkle, and a zip made with `ditto`'s flags that leave out extended attributes.
- **Where updates live:** the feeds are in `docs/`, served by GitHub Pages, and the downloads are attached to GitHub releases. The update signing key is made here, and never goes in the repository.
- **The Mac's runner** is restarted by the app that replaced its copy (C8), which has to work after a Sparkle update too.
- **The runner's updates:** `transom update` on servers, from a signed feed, restarting the runner without losing unsaved edits.

**Done when:** a notarized build installs on a Mac that has never run Transom, runs its own runner, and updates itself, and a headless server updates its runner.
