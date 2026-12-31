# C13. Themes

**Phase C: The Mac app** · UI, 1 session, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **Transom Light and Transom Dark** (§10), switching with the system.
- **From 16 colors to the editor's roles:** keywords, strings, comments, types, functions, variables, numbers, tags, attributes, problems, search matches, Git marks, and the rest.
- **Check contrast** in both, comments and gray text above all.
- **A theme is a file,** shared with the Linux app, so more can be added later. Your own go in the settings folder (§9).
- **The rest of the window** uses the system's colors, with the editor's background carried into the tabs where it looks right.
- **The editor's fonts** are a list, in the order you prefer them (§10). The first one the device has is used, in every open editor at once.
  - **Each font has its own size, space between lines, and ligatures,** kept together, since the same size looks bigger in one font than in another. A fallback never takes the size of the font it stands in for.
  - **SF Mono,** or the system's own monospaced font on Linux, is always last, and also has its own size.
  - **Font files in the settings folder's `Fonts` folder** are loaded for Transom alone, with nothing installed on the device. They're offered beside the installed ones, and an installed font goes before a file of the same one.
  - **Adding one** offers only monospaced fonts, each shown in itself.
  - **A file that isn't a font, or is a damaged one,** is left out, and Settings says which.
  - **One the device doesn't have** stays in the list, marked as missing here, with its settings. It's never dropped from a shared settings folder, and is used as soon as the device has it.
  - **Space between lines** keeps the text in the middle of its row, and the cursor and selection as tall as the row.
  - C14's Settings window shows these. Until then, they're set from the View menu.

**Done when:** you like both themes on PHP, TSX, Twig, CSS, and Swift, your own font looks right at the size and line spacing you want, taking it away falls back to the next one at its own size, and §6's targets still hold with it.

---

## Progress

- [x] Both themes, as files in `Themes/`, and your own from the settings folder
- [x] Contrast, checked by a test
- [x] The list of fonts, with files from the settings folder, set from View > Font
- [x] Tried in the app, in light and dark: PHP, TSX, Twig, CSS, Swift, and Markdown, an installed font and one from a file, taking that file away, a damaged file, and a theme of one's own
- [x] Your word on both themes, in an installed build

## Measured

The time on the main thread, drawing included, in a Debug build on an M4 Mac. The file is PHP with 25,000 lines, wrapped, with every invisible character showing.

| Median and worst | System font | Inconsolata, 15 pt, 1.6 line spacing, ligatures on |
| --- | --- | --- |
| A key | 0.3 ms, 0.4 ms | 0.3 ms, 0.4 ms |
| A frame of scrolling | 0.5 ms, 0.7 ms | 0.4 ms, 0.7 ms |

## Decisions

- **The palette was hard to read in places.** Its gray was 3.7 to 1 against the light background, and 3.0 to 1 against the dark one. Light's orange and yellow were short of 4.5 too, and its red and orange looked the same. §10 has the colors as they are now. The cursor and selection keep the palette's orange.
- **Which color each kind of code has:** keywords, operators, and tags are orange, strings yellow, functions and attributes green, properties and annotations teal, variables and parameters red, and numbers and constants purple. Types and namespaces are plain text. Headings and strong text are bold, and emphasis is italic where the font has it.
- **Git's marks keep colors of their own,** since the palette has no blue.
- **A theme can leave out anything but its appearance.** With only a palette, all of its colors go where Transom's do. `Themes/README.md` says what's in one.
- **Each theme is light or dark,** and View > Theme chooses one for each.
- **The tab in front** has the editor's background in light, and the system's own fill in dark, where the editor's is darker than the bar and looks pressed in. The breadcrumbs have the editor's background in both.
- **A font that's added goes first,** and starts at 13 pt with 1.25 line spacing and no ligatures.
- **The commands for size, spacing, and ligatures change the font in use.** Larger and smaller are ⌃⇧. and ⌃⇧, as in PHPStorm.
- **Whether a font is monospaced is measured,** since some fonts for code don't say so.
- **Show Settings Folder in Finder,** in the app's menu, makes the `Themes` and `Fonts` folders too.

## Limits

- **Only a family's regular weight** can be chosen, with its bold and italic.
- **Both folders are read** when the app starts, when it comes to the front, and when their menus open. C14 watches them.
- **The fields and lists for finding** use the system's font.

## For the slices that build on this

- **C14:** `ChosenFontsMenu` and `AddFontMenu` have what its Settings window needs, and go away with it. In iCloud, a font that isn't downloaded has to be asked for off the main thread, since `FontLibrary` reads files on it.
- **D5:** the core's `ThemeRole` has `Error`, `Warning`, and `Information`, which `EditorTheme` doesn't pass on yet.
- **G3:** `Scripts/tested-code.sh` has to count `Themes/` among the Linux app's files.
