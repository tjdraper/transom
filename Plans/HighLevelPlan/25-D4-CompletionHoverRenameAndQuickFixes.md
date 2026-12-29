# D4. Completion, hover, rename, and quick fixes

**Phase D: Languages** · UI, 2–3 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Completion** as you type, with documentation beside it, adding imports, and snippets. It never holds up typing, and a late answer is dropped.
- **Parameters** show by themselves while typing a call (§9).
- **Hover** shows types and documentation.
- **Rename** on ⌥R, previewing changes across files. As in PHPStorm, the changes stay unsaved, in files that aren't open too, until each is saved or Save All is used (§5). It's undone as one step.
- **Move** on ⇧⌥⌘M, for a class or a file, updating its namespace and imports, with the same preview and rules. Languages whose server can't do it leave the command dimmed.
- **Quick fixes** on ⌥⏎, from the language server, and from linters once D5 is done.
- **Reformatting and organizing imports.**
- **Over a slow connection,** words already in the open files are offered at once, and the server's answers join them.

**Done when:** renaming a PHP class used across a project changes every use, saves nothing by itself, and undoes in one step, and writing a new PHP class and a new React component feels as quick as in PHPStorm, with the runner and the app on different computers.
