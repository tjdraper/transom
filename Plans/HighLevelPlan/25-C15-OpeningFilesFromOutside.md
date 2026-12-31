# C15. Opening files from outside Transom

**Phase C: The Mac app** · Mixed, 1–2 sessions, installed build

References like §3 point to [00-Info.md](00-Info.md).

- **The `transom` command** on the PATH, opening a file at a line and column, and waiting until it's closed with `--wait`, so it works as Git's editor.
- **Opening files and folders from Finder,** by dropping them on the Dock icon, or on an editor or its tabs, and with ⌘O, including a file in no project. A folder opens as a project.
  - A file in an open project opens as a tab there, even when another project is in front.
  - Any other file opens in a window with no tree, like C2's file windows but belonging to no project. It's never mixed in with a project's tabs.
  - More of those follow "Prefer tabs when opening documents" in System Settings: tabs in that window, or a window each.
  - A file from a project that isn't open opens the same way, with a command to open its project.
  - ⌘S, ⌥⌘S, and the unsaved count work there too.

**Done when:** Git uses Transom as its editor, and a file opened from Finder, the Dock, ⌘O, or the `transom` command goes to the right window, whether its project is open, closed, or there isn't one.

---

## Progress

- [x] The protocol for `--wait`, with its fixture, and the runner's side of it
- [x] The `transom` command opens files and folders, with a line and column, and waits with `--wait`
- [x] Files in no project, or whose project isn't open, in windows of their own, with ⌘S, ⌥⌘S, the unsaved count, and relaunching
- [x] ⌘O, Finder, and dropping on an editor or its tabs, tried by hand with a scratch copy
- [x] Git with a scratch copy as its editor: saved and closed, closed unsaved and then saved or not, cancelled, quit, and killed
- [x] In an installed build: the command starting the app when it isn't open, and dropping on the Dock icon
- [x] In an installed build: installing the command, which needs a password
- [x] ⌘O for a file on another computer

## Decisions

**Where a file goes:**

- **It's in a project when any of its paths is:** the one it was named with, or that without symlinks. A link in a project is the project's own file, wherever it leads. With one open project inside another, the inner one gets it.
- **One that's open already** comes forward, whatever macOS's setting for tabs is.
- **Open This File's Project** works for projects on the list of recent ones. It moves the file's tab there, with its unsaved edits. A project that's opened any other way leaves such tabs where they are.
- **Dropped on an editor,** a file that belongs in that window opens where it's dropped, at an edge as a split. Any other opens in its own window, and a folder as a project. A tree still copies what's dropped on it.
- **Files without a project share one unsaved count on each runner,** and one Save All. The runner already kept their list apart. A file closed with unsaved edits, in a project that isn't open, is counted in that project instead.
- **Transom is only an alternate** for every kind of file, so it takes over nothing in Finder, and is in Open With for all of them.

**The command:**

- **What isn't a command is a path.** A file named like a command needs its folder, as in `./status`. One whose own name ends like a line number is that file. A path that isn't there is an error, since nothing makes a file but saving it.
- **`--wait` waits for the file's last tab,** in any window. Only files can be waited for.
- **Closing asks about unsaved edits while a command waits,** and only then. Git goes on with the file as it is on the disk, so edits left behind would be missing from the commit, and turn up in the next one's message. Don't Save throws them away.
- **Quitting counts as closing,** with the same question. If the app goes away any other way, the command fails, so Git stops and doesn't commit a message nobody finished.
- **The command brings the app forward,** by asking macOS to open it, since an app can't do that by itself while another is in use.
- **It's installed as a link in `/usr/local/bin`,** from the settings or the app's menu, with an administrator's password. Only an earlier link to Transom is replaced.

## Notes for later slices

- **C19:** the first run can offer the command with `CommandLineTool`. An app that runs from its download has to be moved first, which it says.
- **G1, G2, G6:** `Runner/internal/command/open_app.go` starts and shows the app only on a Mac. Linux needs its own there.
