# G2. The Linux tree, tabs, and editor

**Phase G: The Linux app** · UI, 4 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **C1, C2, and C4 to C8 on Linux:** the tree, file tabs, split editors, file windows, status bar, editing, very large files, dragging files in and out, find, folding, display, the breadcrumbs' path, the settings file, Git marks, and images. C3's languages come with the core.
- **The text view** from A2, over the same core, so editing behaves the same as on the Mac.
- **Wayland:** text entry through fcitx5, fractional scaling, the clipboard and primary selection, and dragging files.
- **Dragging files in and out** does all that C6 does, between the tree and a file manager, whichever computer the project is on. Wayland has nothing like macOS's promised files, so ones from another computer are fetched to a temporary folder when the other app asks for them, and offered from there. If a file manager gives up before a large one has arrived, Save a Copy… still works. Try it with Omarchy's file manager early, since that decides how it's built.

**Done when:** C4's to C8's checks pass on Omarchy, with Orca in place of VoiceOver, and §6's targets hold there.
