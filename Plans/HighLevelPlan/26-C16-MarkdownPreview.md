# C16. Markdown preview

**Phase C: The Mac app** · UI, 4–5 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **A preview of Markdown files,** chosen as an SVG's is (C8): Show Code, Show Code and Preview, and Show Preview, in View > Preview and with the buttons at the right of the breadcrumbs. It's kept for each tab, and follows typing, before saving.
  - **All that GitHub's Markdown has:** headings, emphasis, lists, task lists, tables, quotes, code blocks, links, images, footnotes, and alerts. Code blocks are highlighted with C3's languages, and front matter shows as a small block of its own.
  - **HTML is rendered,** in blocks and within a line, as [CommonMark](https://spec.commonmark.org/current/#html-blocks) says, with the Markdown inside it read where the spec reads it. It's what GitHub shows:
    - Headings, paragraphs, `<div>`, `<br>`, `<hr>`, lists, tables with `rowspan` and `colspan`, `<details>`, `<img>` and `<picture>`, links, `<kbd>`, `<sub>`, `<sup>`, `<ins>`, `<del>`, `<mark>`, and the rest of the tags that GitHub keeps.
    - Their attributes too, such as `align`, `width`, `height`, `open`, and an `id` that a link goes to. `<picture>` follows light and dark.
    - A tag it doesn't know shows what's inside it, as a browser does. Comments are hidden.
  - **It's drawn with the system's own text,** never a web view. Code has the editor's font and theme (C13), and prose has the system's font.
  - **The core reads the Markdown** into headings, paragraphs, tables, and the rest, each with its place in the text. Every app shows the same thing, and draws it its own way.
  - **It can be selected, copied, searched with ⌘F, zoomed, and read by VoiceOver.**
- **The code and the preview scroll together** in Show Code and Preview:
  - Scrolling either one keeps the same part of the text at the top of both. Between two blocks, it moves evenly, so a tall image or table doesn't make the other side jump.
  - Moving the cursor or typing in the code brings that block into view in the preview, and clicking a block in the preview goes to it in the code.
  - A command turns this off, and it's remembered.
- **Editing in the preview,** a fourth choice beside the other three:
  - It looks like the preview, and takes typing, selecting, pasting, and the editor's own shortcuts. The marks around what the cursor is in, such as `**` or `#`, show while it's there, and are hidden again after.
  - **Typing Markdown makes what it says:** `# ` starts a heading, `- ` a list, and Return goes on with the list. Task boxes can be clicked, and Tab goes through a table's cells.
  - **Commands** for bold, italic, code, links, headings, and lists work here and in the code alike.
  - **It changes the same text as the code does,** with the same undo, unsaved state, and merging. Only what was edited changes, and the rest stays as it was, byte for byte: its line breaks, its kind of bullet, its table's spacing, and its trailing spaces. Nothing is ever written out again from the preview.
  - Anything it can't edit in place, such as a block of HTML, is edited as its code, there in the preview.
- **What a file says never runs or loads anything by itself:**
  - The tags that GitHub's Markdown filters out, such as `<script>`, `<style>`, and `<iframe>`, show as text. So do `<object>`, `<embed>`, and forms. Attributes that run something, such as `onclick`, and `style` are ignored.
  - Images in the project show, from Markdown or HTML, read by its runner. One on the internet isn't loaded until it's clicked, since loading it tells its server who's reading.
  - A link to a file or heading in the project opens it here. Only `http`, `https`, and `mailto` links open in another app, and hovering shows where one goes.
- **Speed:** §6's targets hold, with the preview worked out on another thread, and only the blocks that changed drawn again. Past a limit, a very long file's preview says that it's too large.

**Order:** the preview first, then scrolling together, then editing in it. Each can be used without the next.

**Tests:** the core reads a sample of every kind of block, and CommonMark's and GitHub's own examples, HTML included. After editing in the preview, the text is compared byte for byte, across random edits that are undone too. A file with scripts, remote images, and odd links loads and runs nothing.

**Done when:** you've read and edited a real README with HTML in it and a long plan in all four ways, both sides stay together to the end of the long one, and a file edited in the preview differs only where you edited it.
