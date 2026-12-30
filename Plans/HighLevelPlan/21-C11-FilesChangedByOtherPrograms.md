# C11. Files changed by other programs

**Phase C: The Mac app** · Mixed, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

The app's side of §5, on top of B3.

- **Reloading in place** without a flash, keeping the cursor, selection, scroll position, and folds, by applying only the lines that changed.
- **Undo past a reload,** as one step.
- **The conflict bar:** Compare, Keep Mine, and Use the File's.
- **Compare:** both versions side by side, choosing change by change.
- **Deleted and renamed files:** a deleted file's tab stays open and marked, and can be saved again. A renamed one follows its new name when the runner can tell.
- **Edits from a device that was disconnected** use the same merging and the same bar.
- **Many files at once,** such as after switching branches, without a notice for each.

**Done when:** an agent can rewrite files open in Transom while you type in one of them, and nothing either of you wrote is lost.
