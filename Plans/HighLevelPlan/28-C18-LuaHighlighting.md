# C18. Lua highlighting

**Phase C: The Mac app** · Engine, 1 session

References like §3 point to [00-Info.md](00-Info.md).

- **The app's half of a language module for Lua** (§8), as C3 made for the others: `.lua` files and scripts whose first line names Lua, highlighting, folding, comments, brackets, and indentation inside `function`, `if`, `for`, `while`, and `repeat`.
- **The parser** is copied in with `Scripts/update-grammars.py`, with its license. Choose one that reads Lua 5.1 to 5.4, and LuaJIT's additions.
- **Lua inside Markdown** code blocks is highlighted too.
- **A sample file,** with its highlighting checked by the core's tests on the Mac, in an iPhone simulator, and on Linux.
- **Every app gets it from the core,** so Linux, iPad, and iPhone need nothing of their own.

Its language server is [D7](36-D7-LuaLanguageServer.md).

**Done when:** a real Lua file is highlighted, folded, and indented correctly in the Mac app, and the sample passes on all three platforms.

---

## Progress

- [x] The parser, copied in with its license
- [x] The module, with a sample that has a bit of everything in Lua 5.1 to 5.5 and LuaJIT
- [x] Indentation for blocks that open in the middle of a line
- [x] The core's tests on the Mac, in an iPhone simulator, and on Linux
- [x] Tried in a scratch copy of the Mac app: a real file highlighted and folded, code typed with its indentation, and Lua in a Markdown file

## Decisions

- **The parser is Grammar Grove's,** as for CSS, SCSS, Less, and Dockerfile. In the better known one that it comes from, a string that starts with `--[[` turns into a comment, and can take the rest of the file with it. It also reads LuaJIT's newer syntax, such as `?.`, `+=`, and `continue`. Its hand-written code was read before it was added, and has to be read again before updating it.
- **Two new fields in `module.json`, `blockStarts` and `blockEnds`,** name the words that open and close a block anywhere in a line. Lua needs them for `f(function()` and `local a = function(b)`, which the fields for a line's first or last word can't tell.
- **`end` goes back to where its block starts,** by counting the words above it. That also works below a condition or a statement over several lines.
- **Typing `end` inside closed brackets moves it out too,** as in `f(function() … end)`, where the `)` was there first.
- **A block comment around code with `]]` in it,** such as `a[b[1]]`, gets `--[=[` and `]=]`, since the code would otherwise end it.
- **Also highlighted inside Lua:** C in LuaJIT's `ffi.cdef`, and another language in a string after a `language=` comment.
- **Also Lua by name:** `.rockspec`, `.nse`, and `.wlua` files, `.luacheckrc`, `.luacov`, and `.busted`.

## Limits

- **`end` isn't added by itself** after a block is opened, as in the other languages without braces.
- **Typing a name that starts with `end`,** such as `endpoint`, at the start of a line moves the line out at the `d`, as fish and Bash do with theirs.
- **`---@param` and the like** are ordinary comments.
- **A condition over several lines, indented deeper than a block,** keeps that on the next line, and re-indenting the lines brings it to one step.

## For the slices that build on this

- **D7:** The runner's half goes in `Languages/lua/module.json`. `Runner/internal/languages` refuses a field it doesn't know, so a new one goes there too.
