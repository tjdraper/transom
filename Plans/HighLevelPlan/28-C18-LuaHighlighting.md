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
