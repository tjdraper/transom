# F2. Transom on iPad

**Phase F: iPad and iPhone** · UI, 2–3 sessions, TestFlight

References like §3 point to [00-Info.md](00-Info.md).

- **The Mac's layout** in a wide window: sidebar, tabs, editor, and status bar. A narrow one uses F3's.
- **The menu bar and ⌘-hold list,** from C10's commands. Shortcuts match the Mac's, and can be changed in the app's settings, as in C10.
- **File tabs** have the thin lines between them from C2, and their shortcuts while a keyboard is attached, with the setting to turn those off.
- **The palette and Save As,** as in C10. The sheet for Save As lists files to save over, and makes new folders.
- **Go to File, recent files, and finding and replacing in files,** as in C12. In a narrow window or on iPhone, the results fill the screen, and the file opens over them in place of the preview.
- **Scratch files,** as in C2, on iPhone too, from any runner.
- **Files in no project,** as in C15: Open takes a file or a folder on any runner, and a file whose project isn't open gets a window without a tree. On iPhone, it opens over the tree. There's no `transom` command, and nothing opens from the Files app, since iPadOS keeps those files from every runner.
- **Touch:** selecting, dragging the cursor, and tapping gutter marks big enough to hit. A long press offers the definition, callers, and rename.
- **The pointer** works as on the Mac, ⌘-click included.
- **Breadcrumbs** as on the Mac, in a wide window.
- **Finding, folding, and how files look,** as in C7. The folding arrows always show, since a finger can't point at the gutter first.
- **Git marks, images, PDFs, and previews of SVGs,** as in C8, with the border of a file that's new to Git, and the tree's marks, as in C9. Any other binary file is offered to other apps from the share sheet, as a copy.
- **Files changed by other programs and devices,** as in C11: the bar over the editor, Compare, and the marks on tabs. In a narrow window or on iPhone, Compare shows one version above the other for each change, since there's no room side by side.
- **Automatic saving,** as in C17, on iPhone too. Leaving the app also counts as leaving the file.
- **The Markdown preview,** as in C16: beside the code, scrolling with it, and edited in place. The commands for bold, lists, and the rest are above the keyboard too.
- **Dragging files in and out,** as in C6, to and from the Files app and others beside it. On iPhone, the same is in a file's menu.
- **Themes, and the list of fonts with a size, space between lines, and ligatures for each,** as in C13, on iPhone too.
- **Several windows,** including beside another app.
- **Coming back from the background** reconnects at once, with nothing typed lost. The app keeps unsent edits on the device (§5).
- **Choosing the settings folder** (§9), on iPad and iPhone alike:
  - It's picked in the Files app, from iCloud Drive or any other place that shows there, and iOS goes on allowing it after a relaunch. If it stops, the app says so and asks for the folder again, using the last settings meanwhile.
  - iOS downloads a file only when it's asked for, so the app asks for the settings when it opens and when it comes back from the background.
  - Files in its `Fonts` folder are downloaded and loaded too, and the next font in the list is used until they're here.
  - Fonts from C13's list that iPadOS has are used, including ones an app has installed, which iPadOS lets Transom use only after asking.
  - Everything else follows C14's rules, `changedAt` and values that are only on one device included. Shortcuts are the Mac's.
- **Debugging** shows in the same layout as the Mac's.

**Done when:** you can do an hour of real work on the iPad with a keyboard, make a small fix without one, and see a setting changed on the Mac, and a font that only the settings folder has.
