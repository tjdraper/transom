# D5. Linters and fixers, with the problems list

**Phase D: Languages** · Mixed, 2–3 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Every linter and fixer in §8,** each described in its language's module.
- **The nearest config wins,** with each tool's own rules (§8). Test with a real monorepo that has PHPStan and PHPCS configs in several sub-projects.
- **ESLint** in both config styles, old and new. Keep it running between checks, since starting it is most of the wait.
- **PHPStan** runs on save, with its cache, on the whole sub-project when that's what its config needs.
- **Unsaved text** is checked where the tool can take it, from standard input or, for PHPStan 2.1.17 and later, with its editor mode. Otherwise the check waits for a save.
- **Files changed but not open,** such as after Rename, are checked once they're saved.
- **Inline:** underlines, the message on hover or beside the line, gutter marks, and F2 for the next problem.
- **The problems list** for the file or the project, grouped by tool.
- **Fixing:** the file, the project, or one problem, and optionally on save. It's one undo step, and never runs on an automatic save (C17).
- **A tool that fails** says why, in full, such as a broken config or a missing PHP extension.

**Done when:** a file in a sub-project is checked with that sub-project's config and copy of the tool, and every fixer in §8 has been run on a real file.
