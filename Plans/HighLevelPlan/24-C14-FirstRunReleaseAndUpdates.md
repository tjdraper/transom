# C14. First run, release, and updates

**Phase C: The Mac app** · Mixed, 2–3 sessions, installed build, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **First run:** turning on this computer's runner, the permissions macOS asks for, adding another runner, and opening a project.
- **Settings:** a proper Mac Settings window, which C10 made for the shortcuts. Settings about how the app looks and behaves stay on the device. Settings about a project's tools stay on its runner. It includes C7's choice to wrap lines, and C13's list of fonts.
- **Choosing the settings folder** (§9), in Settings and on first run:
  - Pointing at a folder that already has settings uses them. Pointing at an empty one copies this device's there. When both have some, it asks which to keep.
  - A change made on another device shows here once the folder has it, without a relaunch, a font file added to its `Fonts` folder included. The folder is watched, never polled.
  - Two devices changing different settings at the same time keep both changes. A file that can't be read is left alone, and said to be so.
  - When the folder can't be reached, or iCloud hasn't downloaded it, the last settings go on being used. They're never replaced with the defaults.
  - A setting from the folder never runs anything, since anyone who can write there could change it.
- **The `transom` command** on the PATH, opening a file at a line and column, and waiting until it's closed with `--wait`, so it works as Git's editor.
- **Opening files and folders from Finder,** by dropping them on the Dock icon, and with ⌘O, including a file in no project. A folder opens as a project.
  - A file in an open project opens as a tab there, even when another project is in front.
  - Any other file opens in a window with no tree, like C2's file windows but belonging to no project. It's never mixed in with a project's tabs.
  - More of those follow "Prefer tabs when opening documents" in System Settings: tabs in that window, or a window each.
  - A file from a project that isn't open opens the same way, with a command to open its project.
  - ⌘S, ⌥⌘S, and the unsaved count work there too.
- **Where updates live:** the feeds are in `docs/`, served by GitHub Pages, and the downloads are attached to GitHub releases. The update signing key is made here, and never goes in the repository.
- **The Mac's runner** is restarted by the app that replaced its copy (C8), which has to work after a Sparkle update too.
- **The runner's updates:** `transom update` on servers, from a signed feed, restarting the runner without losing unsaved edits.
- **Release:** Developer ID, notarization, Sparkle, and a zip made with `ditto`'s flags that leave out extended attributes.

**Done when:** a notarized build installs on a Mac that has never run Transom, runs its own runner, and updates itself, two Macs share settings through iCloud Drive, and a headless server updates its runner.
