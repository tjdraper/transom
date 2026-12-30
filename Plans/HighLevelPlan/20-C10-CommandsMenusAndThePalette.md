# C10. Commands, menus, shortcuts, and the command palette

**Phase C: The Mac app** · UI, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The one list of commands** (§9), kept where the Linux app can use it too, such as a JSON file that both apps read.
- **The menu bar** made from it: File, Edit, Selection, View, Go, Code, Debug, Window, and Help. Unavailable commands are dimmed.
- **The palette,** on ⌘P and ⇧⌘P, with fuzzy matching, recently used commands first, and each command's menu and shortcut shown.
- **PHPStorm's shortcuts** with §9's differences. Go through PHPStorm's macOS keymap once, and list here any command left without a shortcut.
- **⌘S saves the file being edited, and ⌥⌘S saves all** (§5), from C2.
- **Save As, on ⇧⌘S,** asks for a name and folder on the file's own runner. The tab then shows the new file, as in other Mac apps, and the old one stays as it was last saved. It never replaces a file without asking. The protocol has no message for this yet, so it's worked out here.
- **⌥R** types ® on a Mac, so the editor has to take it before the text system does.
- **The shortcut settings:** search by name or by pressing keys, change, add a second one, reset, and see conflicts. Only what was changed is written to the settings folder (§9), with Apple devices and Linux apart.

**Done when:** a test proves every command is in a menu and the palette, and no two share a shortcut in the same place.
