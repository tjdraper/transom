# D3. Language servers and navigation

**Phase D: Languages** · Mixed, 3–4 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

Starts with PHP and TypeScript.

- **Settle PHP first.** Compare PHPantom with PHPStorm on your real projects: definitions, callers, implementations, and generics from PHPDoc. Record what each misses. If PHPantom isn't enough, try the others before building on it.
- **PHPantom runs PHPStan, PHPCS, and formatters itself,** and asks its own trust question. Give it Transom's trust answer, and turn its tools off, so D5 runs them once, with D2's settings.
- **Check TypeScript 7's language server** the same way, on a Next.js project. Transom's own copy serves every project, older ones included, since earlier versions don't speak the Language Server Protocol. Record where its errors differ from the project's own version. If that's too often, use a wrapper around the project's version there.
- **Starting and stopping** servers on demand, one for each sub-project that needs its own (§7), and restarting one that crashes.
- **The memory limit:** on Linux, systemd enforces it. On the Mac, the runner checks memory only while a language server is running, and stops the one unused longest.
- **⌘-click** goes to the definition, or lists callers when you're already on it. So does ⌘B, which is Bold in Markdown files (C16), so its command has `"notLanguage": "markdown"`. Several results show in a list with a preview.
- **The gutter** marks interfaces, implementations, and overridden methods, and jumps both ways.
- **Going back and forward** through the places you've been.
- **Outline and go to symbol,** for the file.
- **C7's breadcrumbs go on into the code,** from the same symbols as the outline: after the file's name, the class and the method the cursor is in. Clicking one lists the others beside it, and choosing one goes there. They follow the cursor without ever holding up typing. A file whose language has no server shows only its path.
- **Indexing** shows in the status bar.

**Done when:** ⌘-click goes to a definition or lists callers, and the gutter moves between interfaces and implementations, in one of your PHP projects and one Next.js project.
