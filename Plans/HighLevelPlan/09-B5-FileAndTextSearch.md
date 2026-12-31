# B5. File and text search

**Phase B: The runner** · Engine, 1 session

References like §3 point to [00-Info.md](00-Info.md).

- **Finding files by name,** with fuzzy matching on parts of the path, and recent files first.
- **Finding text** with plain text, whole words, matching case, and regular expressions, and with folders and patterns to include or leave out.
- **Results arrive as they're found,** and stop when the search is cancelled.
- **Unsaved edits are searched too,** in place of the file on disk.
- **Ignored folders** are left out unless included (§7).
- **Replacing across files** returns a preview first, then applies through B3, so it can't overwrite a change you haven't seen.
- **Compare bundling ripgrep with searching in Go** on your largest project, and record which was chosen and why.

**Done when:** file names match within one frame of typing on the largest project here, and the first text results show in under 100 ms.

---

## Progress

- [x] Finding files by name, with the ones opened recently first
- [x] Finding text, with every option, as it's found, until it's cancelled
- [x] Unsaved edits searched in place of the file, a deleted file's included
- [x] Ignored folders left out unless included
- [x] Replacing across files, through B3, compared byte for byte in every encoding and with both kinds of line ending
- [x] ripgrep compared with searching in Go
- [x] Checked on a copy of a project with 372,000 files on a Mac, and on a made-up one with 300,000 on Linux

## Measured

From the request to the answer, over the Unix socket:

| | Mac | Linux |
| --- | --- | --- |
| Files by name | 0.3 ms, 1.1 ms at worst | 0.3 ms, 1.1 ms at worst |
| The same, with all the ignored files | 4 ms, 17 ms at worst | 3 ms, 13 ms at worst |
| The first of those, which lists every folder | 1.1 to 2.2 s | 0.1 s |
| The first text results | 2 to 6 ms, 23 ms at worst | 1 ms |
| All the text results | 8 to 12 ms | 2 to 10 ms |

The names of all 372,000 files take 57 MB while they're kept.

## Decisions

- **Text is searched in Go, not with ripgrep.** On the large project, ripgrep took 17 ms where Go took 10, since it has to start each time. Across 65,000 package files already in memory, both took 0.45 s, and Go took 0.6 s against 0.42 s for a pattern with no plain text in it. Both found the same number of matches for all nine queries compared. ripgrep would also need a copy for each system, and couldn't search unsaved edits, or say which revision and place a match has in the text that Transom edits.
- **A text search always reads the folders afresh.** Only finding by name keeps anything, and only while the project is open. Names are read again where the project's watch says something changed, at the next search, so nothing runs while nobody searches.
- **Folders that aren't watched are checked by their times,** at most every 5 seconds, beside a search. The names of ignored files are let go after 5 minutes without a search that wants them.
- **A recent file gets a head start, and isn't always first.** A much better match, such as the whole name, still wins. The time a file was last opened is kept with its document, so it follows a file that's renamed.
- **A search's `revision` covers the encoding too.** The same bytes are another text in another encoding, and a replacement would have gone in the wrong place.
- **`\r\n` counts as one line ending,** so a pattern never splits one, and a new line in a replacement becomes what the file has.
- **Replacements have the find bar's letters for case,** such as `\U`, since C12.
- **What means nothing in a replacement stays as it is.** `$total` is common in PHP, and dropping it silently would lose text.

## Limits

- A file made in an ignored folder can be missing from the first answers by name.
- The first search after a restart is as slow as the disk. Reading 65,000 package files for the first time took 7 s.
- Links aren't searched for text, since what they lead to is searched where it is, or is outside the project.
- A name typed with an accent doesn't match one that's stored as a letter and a separate accent.
- A match is never empty, so `^` can't be used to add something to every line. `^(.)` can.
- A search stops at 10,000 matches, or 2 MiB of replacements.

## For the slices that build on this

- **C12:** ask `search/files` with an empty `query` when Go to File opens. It gives the recent files, and has the runner read the names before anything is typed. Cancel the last search with each letter. The app takes `:42` off the end of what's typed, and sends the rest.
- **C12:** `limited` means there was more to find, so Replace in Files has to say that it isn't everything.
- **D2 and D3:** `walking` goes through a project's folders on every processor, by the rules for what's ignored.
