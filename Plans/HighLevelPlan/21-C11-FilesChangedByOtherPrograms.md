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

---

## Progress

- [x] Reloading in place, and undoing it as one step
- [x] The bar, with Compare, Keep Mine, and Use the File's
- [x] Compare, side by side, with a choice for each change
- [x] Deleted and renamed files
- [x] Many files at once
- [x] Tried in the app on a scratch project, in light and dark: a script rewrote six open files 40 times while text was typed in one of them, and every word and every change of the script's was in the saved files
- [x] Also tried: switching branches with all of them open, renaming one, deleting one and saving it again, and typing while the runner was off and the file changed

## Decisions

- **Compare is in the tab, in place of the editor,** and lists only the changes, with a few lines around each. More of what's the same shows on a click.
- **Each change can also keep both,** mine first and then the file's. Finish waits until every change has a choice.
- **The arrows work in Compare:** up and down go between changes, and left and right choose a side and go on to the next one.
- **If the file changes again meanwhile,** what was chosen stays for the changes that are still the same, and the others have to be chosen again.
- **Undo takes a choice back,** as it does any change from elsewhere.
- **Between two devices, neither side is called mine.** The text that stays in the file is the last to arrive, which on one of the two is the other's. So it says “Keep What's Here” and “Use Laptop's”.
- **Conflicts with the file come first,** and then each device's. Those that cover the same lines are settled one at a time.
- **⌘S does nothing while there's a conflict,** and flashes the bar. Save All saves the rest, and then names those it left out in one notice.
- **A tab with a conflict has a triangle** in place of the orange dot, whether its file is open yet or not. A deleted file's name has a line through it.
- **The text stays where it is on screen** when the bar comes or goes.
- **Line endings follow the file** when another program changes them, and an empty file takes its indentation and language from the first text written to it.

## Limits

- When another program's changes don't fit in one message, the whole new text is taken as a single change. A cursor or a fold inside it can move.
- Closing the tab of a deleted file that has no unsaved edits lets go of its text, as in other editors.
- Text in Compare can't be selected.
- The bar for another device's edits was only checked by tests, since no second device was paired.
- VoiceOver wasn't listened to.

## For the slices that build on this

- **F2, F3:** `RunnerClient.conflicts`, `settle`, and `useOther`, and `ConflictsToSettle`, are in TransomKit. `ComparedVersions` and `ComparisonRows` draw nothing.
- **G2:** `ConflictComparison` is in the core. Choosing which conflicts come next is in TransomKit, and has to be written again for the C++ client.
