# G2. The Linux tree, tabs, and editor

**Phase G: The Linux app** · UI, 4 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **C1, C2, and C4 to C9 on Linux:** the tree, file tabs, split editors, file windows, status bar, editing, very large files, dragging files in and out, find, folding, display, the breadcrumbs' path, the settings file, Git marks in the gutter and the tree, the border of a file that's new to Git, images, PDFs, and previews of SVGs. C3's languages come with the core.
- **File tabs** have the thin lines between them and their shortcuts, as in C2. The setting to turn the shortcuts off comes with G3's.
- **Scratch files,** as in C2: making, listing, saving, and deleting them, with the language that was chosen. The protocol's part is in `34-a-scratch-file.json`.
- **A file tab moved to a new window** keeps the size of the editor it was in, as in C2. Wayland decides where the window goes.
- **Files changed by other programs and devices,** as in C11: the bar over the editor, Compare, and the marks on tabs. The core's `ConflictComparison` does the comparing.
- **Opening files from outside,** as in C15: the `transom` command, with `--wait` for Git, starting the app when it isn't open and bringing it forward, which Wayland allows only with a token from whoever asks. Also files and folders from a file manager, dropped on an editor or its tabs, and with Ctrl+O, and windows for files in no project.
- **The text view** from A2, over the same core, so editing behaves the same as on the Mac.
- **PDFs** need Qt's PDF view looked at first: whether it selects and searches text, asks before following a link, and is packaged for Omarchy, and what else there is if not.
- **Previews of SVGs** are drawn by Qt, on a thread of their own, with a limit on the time. Check that nothing in one runs or is loaded, as C8's tests do.
- **Wayland:** text entry through fcitx5, fractional scaling, the clipboard and primary selection, and dragging files.
- **Dragging files in and out** does all that C6 does, between the tree and a file manager, whichever computer the project is on. Wayland has nothing like macOS's promised files, so ones from another computer are fetched to a temporary folder when the other app asks for them, and offered from there. If a file manager gives up before a large one has arrived, Save a Copy… still works. Try it with Omarchy's file manager early, since that decides how it's built.

**Done when:** C4's to C9's checks pass on Omarchy, with Orca in place of VoiceOver, and §6's targets hold there.
