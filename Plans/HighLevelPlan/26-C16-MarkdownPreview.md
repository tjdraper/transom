# C16. Markdown preview

**Phase C: The Mac app** · UI, 4–5 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **A preview of Markdown files,** chosen as an SVG's is (C8): Show Code, Show Code and Preview, and Show Preview, in View > Preview and with the buttons at the right of the breadcrumbs. It's kept for each tab, and follows typing, before saving.
  - **All that GitHub's Markdown has:** headings, emphasis, lists, task lists, tables, quotes, code blocks, links, images, footnotes, and alerts. Code blocks are highlighted with C3's languages, and front matter shows as a small block of its own.
  - **HTML is rendered,** in blocks and within a line, as [CommonMark](https://spec.commonmark.org/current/#html-blocks) says, with the Markdown inside it read where the spec reads it. It's what GitHub shows:
    - Headings, paragraphs, `<div>`, `<br>`, `<hr>`, lists, tables with `rowspan` and `colspan`, `<details>`, `<img>` and `<picture>`, links, `<kbd>`, `<sub>`, `<sup>`, `<ins>`, `<del>`, `<mark>`, and the rest of the tags that GitHub keeps.
    - Their attributes too, such as `align`, `width`, `height`, `open`, and an `id` that a link goes to. `<picture>` follows light and dark.
    - A tag it doesn't know shows what's inside it, as a browser does. Comments are hidden.
  - **It's drawn with the system's own text,** never a web view. Code has the editor's font and theme (C13), and prose has the system's font, or the one chosen in Settings.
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
- **Settings, in a Markdown tab of their own,** which the editing preview goes by too:
  - **The font of the text, and its size.** Headings, code, and the room between things are all sized from that one. Code has the editor's font.
  - **Line spacing,** counted as the editor's is, from the font's own height. Blocks of code have the editor's.
  - **The widest that text gets:** Narrow, Medium, Wide, or Full Width. It's only in Settings.
  - **What Markdown files open in:** the code, both, the preview, or the editing preview. It's the code at first.
  - **Curly quotes and apostrophes,** typed in place of straight ones, in the code and the editing preview alike. It's off at first.
  - **Domains to always load images from.** They can also be chosen from an image's own menu, and in View > Preview.
- **Speed:** §6's targets hold, with the preview worked out on another thread, and only the blocks that changed drawn again. Past a limit, a very long file's preview says that it's too large.

**Order:** the preview first, then scrolling together, then editing in it. Each can be used without the next.

**Tests:** the core reads a sample of every kind of block, and CommonMark's and GitHub's own examples, HTML included. After editing in the preview, the text is compared byte for byte, across random edits that are undone too. A file with scripts, remote images, and odd links loads and runs nothing.

**Done when:** you've read and edited a real README with HTML in it and a long plan in all four ways, both sides stay together to the end of the long one, and a file edited in the preview differs only where you edited it.

---

## Progress

- [x] The core reads Markdown and the HTML in it, with every one of CommonMark's and GitHub's examples as a test
- [x] The preview: every kind of block, highlighted code, images, links, `<details>`, find, zoom, and copying as plain text
- [x] Scrolling together, going to the code with a click, and View > Preview > Scroll Code and Preview Together
- [x] Checked by hand in a Debug build on a scratch project: a README with HTML, a file of tables and quotes, and a 200 KB plan. Typing, find, `<details>`, links to a heading in another file, and an edit that outlived the app
- [x] Tried in an installed build, and it all works well
- [x] After trying it: settings for the font, its size, line spacing, and the widest text, and domains that images are always loaded from
- [x] Trying those
- [x] After using it: settings for what files open in, and for curly quotes
- [x] Trying those two
- [ ] Editing in the preview, in this order:
  - [x] A trial of what was least certain: hidden marks, tables, accents, and typing in a long file
  - [x] Trying the trial: it's good, and fast. A heading's marks shouldn't be outside of the text's edge
  - [x] Paragraphs, headings, lists, and quotes: Backspace at the start of an item or a quote, Tab in every list, and task boxes that can be clicked
  - [x] Trying those: all good, once a new task's text went after its box and not in its brackets
  - [x] The Format menu, with its commands in the code too
  - [x] Trying the Format menu
  - [x] Tables, blocks of code, and images: a new row from the last cell, the lines around a block of code, and an image's code below it
  - [x] Trying those
  - [x] HTML as its code, footnotes where they're written, what doesn't show at all, several cursors, and Find and Replace in the file's text
  - [ ] Trying those
    - [x] Most of it is good. Footnotes should be where they're written, and not at the end, but look the same

## Measured

On an M4 Mac:

| | 200 KB | 1 MB |
| --- | --- | --- |
| Reading it and making its text, on another thread | 69 ms | 329 ms |
| Laying it out the first time, on the main thread | 98 ms | 463 ms |
| Laying out one changed character | under 1 ms | 2 ms |

Another theme, font, or size makes all of it again, which takes 2 to 3 seconds for 650 KB in a Debug build.

The core's part of the first is 13 ms for 200 KB, and 8 ms once its code has been highlighted.

Editing, in a Debug build:

| | 20 KB | 200 KB | 980 KB |
| --- | --- | --- | --- |
| Showing a character that's typed | 0.3 ms | 1.4 ms | 6 ms |
| The same in a table's cell | 2 ms | 2 ms | 9 ms |
| The same in HTML as its code | 0.3 ms | 1.8 ms | 8 ms |
| Reading the file again, on another thread | 1 ms | 13 ms | 66 ms |
| Showing what that changed | 0.2 ms | 2 ms | 9 ms |

A letter in a cell makes AppKit lay out everything below the table again, which took 60 ms for each letter at 650 KB. Now only what shows is laid out then, and the rest once typing pauses, in pieces that never hold up the app for more than 40 ms.

Reading a file again that has HTML everywhere takes 17 ms at 200 KB, and 107 ms at 1 MB. With three cursors, one each in text, a cell, and HTML, a letter takes 0.1 ms in the core, a `|` 3 and 25 ms, and Return 10 and 77 ms.

What a key does in the core, before that, for a file of 200 KB and one of 1 MB: a letter in a cell or in code takes less than 0.3 ms, and Return, Tab, or a `|` in one about 5 to 9 ms and 27 to 37 ms.

## Decisions

- **The core has its own reader.** GitHub's, cmark-gfm, doesn't say exactly where the text inside a line is from, which following the code and editing in the preview both need.
- **Markdown and HTML become one tree.** A test reads the HTML of each of CommonMark's examples, and checks that it looks the same as the Markdown.
- **The Mac app draws it as one `NSTextView`,** so selecting, copying, find, and VoiceOver are the system's own. The newer TextKit 2 can't be used, since it has no tables.
- **The preview has the theme's background, text, and links,** as the code beside it does.
- **Tables have their own column widths,** since AppKit makes every column the same. It also ends the app when it joins the borders of a table that's in a box, so each cell draws its own.
- **A table without room for its longest words** brings its cells closer together first, and then makes its text smaller, down to 70%. Only past that does a word break. It can't scroll sideways, since the whole preview is one text view.
- **Half of the room between lines is above the text,** as in the code. AppKit puts all of it below, and the cursor then hung under the letters.
- **An image from the internet** is a box that says which server it's on. A click loads it, with no cookies and nothing kept, and only the next click follows its link.
- **A domain that's always allowed** includes those inside it. When it sends a request on to a server that isn't allowed, the request stops there, and the image's box names that server. The list is in the settings folder, and nothing in a project can add to it.
- **Medium is 860 points wide,** Narrow 640, and Wide 1100. Medium is what it is at first.
- **At 14 points, which the text is at first, code is 13.** It keeps that proportion at other sizes, and doesn't go by the editor's size.
- **Any font can be used for text,** also from the settings folder's `Fonts` folder. One that isn't monospaced is still not offered for code.
- **The shortcuts are ⌃⌘1 for the code, ⌃⌘2 for both, and ⌃⌘3 for the preview,** in the order of the buttons. ⌃⌘4 is for editing in the preview.
- **A link can't leave the project.** One that would, or that's for an app other than a browser or mail, only says so. In a file with no project, its own folder is as far as links go.
- **A link such as `file.php#L20`** goes to the line.
- **Near the end,** the two sides are brought together over the last screenful, so that both reach their ends at once.

- **What files open in is only for a file that's newly opened.** One that's open, or comes back with its window, stays as it was left. One that's opened at a line, such as from a search, shows its code, and so does one that's too large to preview.
- **A straight quote is typed first, and then made curly,** as another undo step. So undoing once brings it back. Quotes stay straight in code, tags, links' addresses, and front matter, and after a `\`. Right after an address they do too, since a curly one would become part of it.
- **They're the English ones,** whatever the system's language is.

**Editing in the preview:**

- **It has the code's own cursor.** Every change goes through the tab's `DocumentView`, so undo, saving, and merging are the code's, and changing to the code keeps the place.
- **AppKit draws it, and never changes its text.** `MarkdownEditingView` takes what's typed, and refuses what AppKit would change by itself.
- **Every byte of a paragraph is on screen,** its marks without any width until the cursor is in what they belong to or right beside it. They're still laid out: AppKit takes a table's cell out of its box when its first character isn't.
- **A heading's `#` is in its line,** at the edge of the text, and the heading moves over while it shows. Out in the margin, it looked out of bounds.
- **What's typed shows right away,** looking like the text around it, and the file is read again after.
- **Return starts a paragraph,** or the next item, and ⇧Return a line in the same one. That's written as `\`, since a project can have spaces at the end of a line removed. In a table's cell it's `<br>`.
- **One empty line between two blocks doesn't show,** and any more do. The cursor's own always does, also in a list or a quote: the file is read as if something was typed there.
- **An item's `-` or `1.` takes the place of its bullet or number,** and a quote's `>` is in its first line. A task's box stays a box, and a click checks it. Typing `- [` and a space makes one, with the cursor after it, and typing the rest of `] ` changes nothing.
- **The file's cursor is always where it's seen.** When it's in something that has gone from the screen, it moves.
- **Tab puts an item in the one before it,** as far in as that one's text or its other items are, with all that's inside it. ⇧Tab takes it out. The items that move get the numbers and the kind of bullet of the list they join, and no other line changes.
- **Backspace where a line's text starts** takes off one thing at a time: a task's box, a level of the list, the bullet, or a level of the quote. Where the text would join the paragraph above, an empty line goes between.
- **Return in an empty item** goes out a level, and at the end, out of the list. In an empty line of a quote, it goes out of the quote. In a list with empty lines between its items, the next item has one too.
- **Copying gives the Markdown,** and a link opens with ⌘-click.

**HTML, and what doesn't show:**

- **A whole block of HTML is edited as its code,** from its first tag to the end of the last, with any Markdown inside it. It looks like itself again once the cursor leaves. Keys do there what they do in the code.
- **Return at the end of it** starts a paragraph below, and at its start, one above, as with a block of code.
- **HTML with a tag that nothing ends is only itself,** up to the first empty line. Otherwise, typing `<div>` would turn the rest of the file into code. The same goes for a comment without an end.
- **Typing `<!--` adds the `-->`,** and typing that anyway goes over it.
- **What there's nothing to see of has a small gray line** that says what it is, such as "2 link addresses". A click or an arrow key opens it as its code. That's for `[name]: address` lines, comments, footnotes that nothing refers to, and HTML that draws nothing. Several right after each other have one line.
- **A comment within a paragraph** is a mark, which shows while the cursor is beside it.
- **Front matter's `---` lines show with the cursor in it,** as fences do. No key can change one of them, but selecting all of it and deleting that takes it away.
- **Edit Block as Code** shows any block that way, such as a table to add a column to, until the cursor leaves it or it's chosen again. It's the whole list or quote, when it's in one. In the code, it can't be chosen.
- **In a `<details>`, only the arrow opens and closes it.** A click on its summary puts the cursor there.

**Footnotes:**

- **They show where they're written,** and not at the end. Otherwise, they look as in the preview, with their number and the ↩, which goes to what refers to them, but without the line above. They were at the end at first, and going back and forth was more than it was worth.
- **The number turns into its `[^1]:` with the cursor in it,** as a heading's `#` shows, and can be edited there.
- **The number in the text turns into its `[^1]` too,** while the cursor is beside it, so that it can be edited or removed.
- **Return makes another paragraph of the footnote,** and Return again in that one, while it's empty, goes out of it.
- **Backspace in one that's empty removes it.**

**Several cursors:**

- **They're added as in the code:** with ⌥⇧-click, ⇧⌥⌘↑ and ⇧⌥⌘↓ for the line above and below on screen, ⌃G and ⌃⌘G for the next and all of the same text, and ⌥⇧G for the ends of the lines. Escape leaves one.
- **Each key does what it does where each cursor is,** so a `|` is a `|` in text and `\|` in a cell. Where it would break a table or a block of code, nothing changes at that cursor. All of it is one undo step.
- **Pasting as many lines as there are cursors** gives each its own, as in the code.

**Find and Replace:**

- **It's the code's own,** with all of its options, and finds what's in the file and not what's on screen. Going to something that's hidden shows it: a link's address, a comment, or HTML as its code.
- **Replacing does to the text what it does in the code,** also in a table, where a `|` makes another cell.

**Tables, blocks of code, and images:**

- **No key can break a table or a block of code.** What would is written another way, such as `|` as `\|` in a cell. Where that can't be done, it beeps, and nothing changes. The core reads the text again to be sure.
- **Tab from a table's last cell adds a row.** When the other rows line up, its cells are as wide as theirs, and otherwise they have only the spaces around text. Backspace at the start of an empty row takes the row away.
- **Return in a cell goes to the one below.** From the last row, it goes below the table, with a line for that when the table ends the file. At the start of a table's first cell, it adds a line above when there's no text there to go to.
- **Text that's pasted in a cell becomes one line.**
- **The spaces at the end of a cell don't show,** apart from those being typed.
- **Return after a line such as `| a | b |` makes a table of it.**
- **A selection across cells can't be removed,** unless it has all of the table's text. Then the whole table goes.
- **A block's fences show when the cursor is in it,** in its box, and aren't on screen otherwise. So do its language and anything after that. The same goes for the code of an image.
- **Typing the first fence adds the last,** so the rest of the file never turns into code. Typing the last one anyway goes over it.
- **Fences stay a pair.** Another `` ` `` in the first goes in the last too, and code with a fence of its own gets longer ones around it.
- **Return at the start of the first fence** adds a line above the block, and at the end of the last fence, one below. ↓ from the last goes to the empty line that ends most files.
- **An arrow key never changes the file.** So a block that's first or last has no line beside it until Return adds one.
- **Backspace next to the first fence's characters** makes plain text of the block, as with a heading's `#`. In the last fence, it goes back into the code, and changes nothing.
- **An image's code is on a line of its own below it,** in the middle of a paragraph too. Return in it goes on after the image.
- **While an image's address is typed,** nothing is read or loaded until the typing pauses for half a second. Otherwise, a server that's always allowed would be asked for each part of the address.
- **Code Block does nothing with the cursor in a table's cell.** With several rows selected, it makes code of the whole table.

**The Format menu:**

- **Its shortcuts,** which work in Markdown files only:

  | Command | Shortcut |
  | --- | --- |
  | Bold, Italic, Link, Strikethrough | ⌘B, ⌘I, ⌘K, ⇧⌘X |
  | Plain Paragraph, Heading 1 to 6 | ⌃⇧0, ⌃⇧1 to ⌃⇧6 |
  | Numbered, Bulleted, and Task List | ⌃⇧7, ⌃⇧8, ⌃⇧9 |
  | Code, Quote, Code Block, Check Task | None |

- **⌘B is Bold in Markdown files,** and will be Go to Definition (D3) in others. The list of commands can say which language a command is for, or isn't, and the shortcut settings go by it.
- **A command does the same in the code and in the preview,** at every cursor, and is one undo step. When everything selected has it already, it's taken off.
- **With nothing selected,** Bold and the like go by the word the cursor is in, or all of the bold text it's in. Elsewhere they add marks to type between. Again at the end of what was typed, the cursor goes on after them, and a space typed last goes along.
- **Bold never takes in the space around the text,** or crosses the edge of a link or of other marks, since Markdown would show the marks. It becomes several bold parts instead.
- **Code keeps what it shows:** `**` around part of it goes around the code, and what's escaped or needs to be gets its `\` changed.
- **Link** puts the cursor where the address goes. In a link, it selects the address. For an address by itself, it puts the cursor where the text goes.
- **A heading is one line,** so the lines of a paragraph are joined.
- **A list with only a cursor** makes one item of the whole paragraph. With several lines selected, each is an item. New items go on with the numbers of a list right above, and have the bullet that the file uses.
- **Task List keeps a number,** as in `1. [ ]`, and takes a heading's marks off, since a task can't be one.
- **Plain Paragraph** takes off one thing at a time: the heading, then the list, then the quote. In code, it takes off the fences.
- **A command does nothing, and beeps,** where it can't be done, such as Bold in a block of code, or where the text would come to say something else.

## Limits

- **The Format menu does nothing in a file over 8 MB.** Below that, a command takes about 30 ms for each MB. One for all of a 1 MB file takes up to a few seconds, since the highlighting follows each of its thousands of changes, as with Replace All.
- **PHP without `<?php`** has no colors in a block of code, as in the code beside it.
- **A whole file inside one `<div>`** is one block of HTML, so all of it turns into code with the cursor in it. Past 50 KB, that has no colors.
- **HTML with a tag that nothing ends** can look different in the editing preview, since what comes after isn't part of it there. So can a file with a comment that has no end, which hides the rest of the file in the preview.
- **With several cursors,** only the main one can be in an empty line of a list or a quote. The others show at the nearest text until something is typed.
- **Selecting a rectangle** is only in the code.
- **A file over 1 MB** has no preview, and says so.
- **Text doesn't flow around an image** with `align="left"` or `align="right"`.
- **GitHub's emoji names, math, and Mermaid** show as they're written.
- **An image with an `http` address** can't be loaded, since macOS only allows `https`.
- **A file over about 40 KB** is laid out again only once a resize pauses.

## For the slices that build on this

- **F2, F3:** `MarkdownLink`, `MarkdownParts`, and `MarkdownFollowing.bands` have the rules, and use little or nothing of AppKit's. The boxes and tables that `MarkdownBuilder` makes have to be drawn another way.
- **G3:** the core's `MarkdownPreview` has everything to draw, down to each cell's place in its table.
- **F2, F3, G3:** `DocumentView::curlTypedQuotes` is called after a quote is typed, when the setting is on.
- **F2, F3, G3:** The core has what each key does in the preview: `typeInPreview`, `removeInPreview`, `joinInPreview`, `insertParagraph`, `insertLineBreak`, `goToCell`, `indentCode`, and `removeEmptyFootnote`. An app says whether the cursor is in text, code, a cell, or something that's edited as its code. The runs of kind `Fence` and `ImageCode` are for it to show while the cursor is in them, and a `Reference` while the mark after it is hidden.
- **F2, F3, G3:** A `Written` block holds what it looks like, and its own runs are its code, to show in place of that while a cursor is in it. One with a `hidden` kind has nothing to look like, and gets a line that says what it is. A footnote that something refers to is a block where it's written.
- **F2, F3, G3:** With several cursors, `typeAtEachCursor` types, and every other key goes between `startEachCursor` and `finishEachCursor`, the last cursor first. Adding a cursor above or below goes by the lines on screen, so each app does that.
- **F2, F3, G3:** `DocumentView::formatMarkdown` does all of the Format menu. An app only has to say which command it was.
