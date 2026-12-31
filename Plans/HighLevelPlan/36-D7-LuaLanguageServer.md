# D7. The Lua language server

**Phase D: Languages** · Engine, 1 session

References like §3 point to [00-Info.md](00-Info.md).

- **lua-language-server,** as the runner's half of C18's module, with everything D3 and D4 do: definitions, callers, completion, hover, rename, and its own errors and warnings in D5's problems list.
- **Installed as D1 says:** after asking, at a pinned version, checked against its checksum. Find out early whether its releases run on every computer the runner supports, Linux on arm64 included.
- **Its settings** come from the project's `.luarc.json`. One can name a plugin, which is Lua code that the server runs, so nothing starts before the project is trusted.
- **Which Lua** a project uses, such as 5.1, 5.4, or LuaJIT, and the names its host program adds, come from those settings too.

**Done when:** definitions, callers, completion, and rename work in a real Lua project, on a Mac's runner and a Linux one, and a plugin named in an untrusted project never runs.
