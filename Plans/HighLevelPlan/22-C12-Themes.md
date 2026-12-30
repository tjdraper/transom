# C12. Themes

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
  - C13's Settings window shows these. Until then, they're set from the View menu.

**Done when:** you like both themes on PHP, TSX, Twig, CSS, and Swift, your own font looks right at the size and line spacing you want, taking it away falls back to the next one at its own size, and §6's targets still hold with it.
