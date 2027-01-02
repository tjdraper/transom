# Architecture

Transom is organized by what people do with it, such as opening a project or searching it, and not by technical layer. A feature's interface, state, and behavior sit together, so it can be understood and changed by reading a few nearby files.

## The parts

| Folder | What it is | Reached by |
| --- | --- | --- |
| `Runner/` | The `transom` binary, in Go: the runner, and the command that talks to it | Every client, only through the protocol |
| `Core/` | The text editor's logic in C++20: text, undo, selections, editing, layout, highlighting, folding, finding, matching names, comparing, indentation, and EditorConfig. It draws nothing | Both apps, directly |
| `Apple/` | The app for Mac, iPad, and iPhone, and `TransomKit`, the protocol's client in Swift | |
| `Linux/` | The app for Linux, in C++20 and Qt 6 Quick, with the protocol's client in `src/Protocol/` | |
| `Protocol/` | The spec, and the fixtures every client tests against | All three clients' tests |
| `Commands/` | The one list of commands, with their menus and shortcuts | Both apps |
| `Themes/` | Transom's own themes, a file each | Both apps |
| `Languages/` | A module for each language | The runner, and the core, which has a copy built in |
| `Grammars/` | Tree-sitter and its parsers, exactly as their authors released them | The core |
| `RE2/` | Google's regular expressions, exactly as released | The core |
| `Scripts/` | Building, testing, releasing, and the Git hooks | |
| `docs/` | The update feeds and release notes, which GitHub Pages serves | The Mac app, and `transom update` |

`Prototype/` is throwaway code from slice A2. Nothing builds on it, and `Scripts/build-and-test.sh` leaves it out.

## Rules between the parts

- **The protocol is the only contract with the runner.** The `transom` command uses it too, and never calls the runner's packages directly.
- **Three clients share fixtures, and no code for the protocol.** The Swift and C++ ones hold texts as the core does. A change to the protocol changes the spec and its fixtures first, then the Go, Swift, and C++ clients.
- **The core knows nothing of AppKit, UIKit, Qt, or the network.** Behavior that should be the same on every platform goes there, with its tests.
- **TransomKit holds the protocol's types and client, and nothing else.** Of the core, it uses only the text. It isn't a place for code the app shares with itself. SwiftLint refuses an interface framework in it.

## Inside each part

- **Runner:** `cmd/transom` reads the arguments and hands off to a package in `internal/`, named for what it does.
- **Core:** public headers are in `include/TransomCore/`, and each is listed in `include/module.modulemap`. Swift reads them too, which rules a few things out: see the root `AGENTS.md`.
- **Apps:** a folder for each feature, with the same name in `Apple/Transom/` and `Linux/src/`, so a feature and its port are easy to find. Add a folder with the slice that needs it, not ahead of time.

## An open file

What's typed passes through these, and what other programs and devices change comes back the same way:

1. **The core's `DocumentView`** is one editor's cursors, scroll position, and layout. The same file can have several, in splits and in other windows.
2. **The core's `Document`** has the text they share, with its undo, and lists what was typed in it.
3. **`OpenFile`,** in the app, passes that on, and makes the changes that arrive. Every tab with the file shares it.
4. **`DocumentLink`,** in TransomKit, is where the main thread and the client meet. Neither waits for the other, and it's what keeps a change from elsewhere from crossing one that's being typed.
5. **`RunnerClient`** holds the conversation with one runner, off the main thread. It puts edits on this computer's disk before it sends them.

### A large one

- **A text is a rope,** in Go (`Runner/internal/rope`) and in the core (`Rope`). Changing one shares everything the change leaves alone, so keep ropes and never copies of the text. Reading all of one is only for opening, merging, and saving, and never on the main thread.
- **While it arrives, its missing parts are in it too,** with their size and lines. That's how the view has room for every line from the start.
- **On disk, a large text is written at most once,** and edits to it are kept as parts of that: `documents/stored.go` in the runner, and `KeptEdits` in TransomKit.

## Highlighting

1. **`Languages/`** says how each language is highlighted. `Scripts/embed-languages.py` copies that into `Core/src/Languages/LanguageTable.cpp`, which is checked in.
2. **`SyntaxTree`** has a tree for the file's language, and one for each piece of another language inside it. An edit reparses only the trees it touches.
3. **`Highlighter`** keeps the styles of the lines on screen. Laying out a view brings them up to date, and stops after 2 ms.
4. **`ParseJob`** does what didn't fit in that. The app runs it on another thread, hands it back, and lays out again. Until then, the lines keep the styles they have, and typing goes on.

## Editing

1. **`DocumentView`** has a method for each command, which works at every cursor. `DocumentViewTyping.cpp` has what a key brings along, such as a closing bracket, and the files beside it have lines, comments, and cursors.
2. **`Surroundings`** says what's around a cursor: whether it's in code, a string, or a comment, in which language, and which bracket belongs with which. It's made for one command, and reads the text as it was before.
3. **`Indenter`** works out how far a line is indented, from the lines above it and what `Languages/` says.
4. **One command is one undo step.** What follows from it, such as a closing brace moving out, joins that step, and so does what saving does to the text.

## Folding

1. **`Languages/`** says what can be folded, and `SyntaxTree` finds it.
2. **`FoldedLines`** has what's folded in one `DocumentView`, and moves it with the text. A hidden line has no rows, so everything that counts rows skips it.
3. **Whatever puts the cursor somewhere hidden opens it,** with `unfoldAround`.

## Finding

1. **`SearchPattern`** is a query that's ready to be looked for, and also makes what replaces a match.
2. **`SearchJob`** looks through a whole text. The app runs it on another thread, and hands it back.
3. **`MatchList`** has what was found in one `DocumentView`, and keeps it with the text. Plain text that's typed is looked at again there and then, and anything more waits for another job.
4. **`EditorFinding`,** in the Mac app, runs the jobs, and does what was asked for once there's an answer. A `FindingPlace` is where it shows that: the code, or a Markdown preview that's being edited.

## Changes since the last commit

1. **The runner** gives the file's text in the last commit, and says when that may be a different one. It never runs anything of the repository's to do so.
2. **`LastCommit`,** in the app, asks for it once all of a file is here, and hands it to the core.
3. **`LineChanges`** has the lines that differ, and keeps them right as the text is edited. A `CompareJob` compares whole texts on another thread.
4. **`ChangeMarks`** draws them in the gutter, and `OldLinesPopover` shows what was there.

## Marks in the file tree

1. **The runner's `comparing` package** compares a project with Git's index and the last commit, as `git status` does, while someone follows a folder in it. `folder.go` has what's found in one folder, `repository.go` what Git has, and `project.go` what has to be read again after a change.
2. **`contents.go`** reads a file only when its size or time isn't the index's. `conversions` has what Git does to line endings, which the gutter's text needs too.
3. **`marking`,** in `connections`, sends each client the marks of the folders it follows.
4. **`ProjectFolders`,** in the app, gives them to its `TreeItem`s, and `FileTreeCell` draws the dot.

## Changes from other programs and devices

1. **The runner** merges them, and says which lines conflict. It only ever asks for a choice, and never makes one.
2. **The core's `applyArriving`** makes the changes as one undo step. Cursors, folds, and the scroll position move with the text.
3. **`FileChangeBar`** is over the editor while there's something to choose, or when the file was deleted. Its buttons are the commands in `ConflictCommands`.
4. **`ConflictComparison`,** in the core, has both whole texts, what differs between them, and what each choice makes of it. `ComparisonView` shows that in place of the editor.
5. **`RunnerClient.settle`** sends what was chosen, and only when the text is still the one it was chosen in. The answer arrives as any change from elsewhere does.

## Files that aren't text

The runner refuses to open one as a document. `FileReading` then reads its beginning, and the rest only if that's an image or a PDF. `Picture` has what came of it, which `PictureView` or `PDFTabView` shows. `OpeningElsewhere` decides whether another app may open anything else.

## Previews

A file with a preview opens as text. `FilePreview` shows what it looks like, beside the editor or in place of it, from the same `Document`. `PreviewInTab` is how a tab switches between them.

- **An SVG's** is `SVGPreview`. `SVGDrawing` has macOS draw it, away from the main thread.
- **A Markdown file's** is `MarkdownFilePreview`, and goes through these:
  1. **The core's `readMarkdown`** makes a `Tree` of the text. `BlockReader` finds its blocks, and `InlineReader` what's in their lines. Each node knows where in the file it's from.
  2. **`elementsOf`** joins that with the file's HTML, as a browser would. What runs or loads something becomes text here.
  3. **`MarkdownPreview`** is what every app draws: blocks, and runs of text in them. It never changes, so any thread can use it. Each block that isn't in another is a part, with a fingerprint that tells whether it changed.
  4. **`MarkdownReading`,** in the Mac app, does all of that on another thread, and has `MarkdownBuilder` make the text of the parts that changed. Only those are replaced on screen.
  5. **`MarkdownParts`** knows where in the file everything on screen is from. `MarkdownFollowing` goes by it to scroll the code and the preview together.
  6. **`MarkdownEditing`** has typing in the preview change the file, through the code's own `DocumentView`. It's read with `readForEditing` then, which leaves out no mark or space. `MarkdownBlocks`, in the core, has what Return, Tab, and Backspace do to lists and quotes, and `TypingPlace` gives the cursor somewhere to be on an empty line. `MarkdownTables` and `MarkdownCode` have what keys do in a cell and in a block of code, and `MarkdownShapes` tells whether an edit would break one. Fences and what an image is written with are in the core's runs, and `MarkdownBuilder` puts them in the text only for what a cursor is in. `WrittenBlocks` finds what's edited as its code, such as HTML, and what doesn't show at all, and `MarkdownWritten` has what keys do at its edges. Footnotes are put back where they're written, with `Tree::putFootnotesBack`. With several cursors, each has its turn in the core's `DocumentView`, and `MarkdownCursors` draws and moves those that AppKit doesn't know of. `MarkdownParts.take` shows what's typed before the file is read again, and `MarkdownHiding` lays out the marks that don't show.
  7. **`formatMarkdown`,** in the core's `DocumentView`, does the Format menu's commands, in the code and the preview alike. `MarkdownSpans` has bold, links, and the rest within a line, and `MarkdownBlockFormat` headings, lists, quotes, and blocks of code. Both read what they made before it's used, and do nothing when the text would say something else.
  8. **`MarkdownLink`** says where a link may lead, and `MarkdownImages` which images are read. Every address in a file goes through the first. `PreviewSettings` has how it looks, and `ImageDomains` the servers that images need no click from.

## Opening from outside

1. **`transom <path>`** asks the runner, which passes it on to an app, in `opening/desk.go`. With `--wait`, the app says when the file's last tab has closed.
2. **`OutsideOpening`** has everything else that opens files from outside: Finder, the Dock, and ⌘O. `OutsideDrop` has what's dropped on an editor.
3. **`FileDestination`** says which window a file belongs in, by every path that `OutsideItem` finds for it.
4. **`Workspace`** is what a window's files belong to. `OpenProject` is one, and `LooseFiles` is a runner's files that are open without a project.
5. **`FinishingForCommand`** asks about unsaved edits before a command goes on without them.

## Commands

1. **`Commands/commands.json`** has every command, with its menu, its shortcuts, and where it works. `CommandActions`, in the app, has what each one does.
2. **`MainMenu`** makes the menu bar from it. macOS asks whatever has the keyboard whether each command can run, and the palette goes by the same answers.
3. **`ShortcutSettings`** has every command's shortcuts as they are now, and says which command one runs when two in different places, or for different languages, share it. `Command.Focus` is where the keyboard is, and the language there.
4. **`CommandPalette`** lists them all, found with the core's `NameQuery`.

## Saving as another file

The runner writes the text to the new path, and moves the document there, in `documents/savingas.go`. The app only hears that its file has another path, as after a rename.

## Saving automatically

1. **`AutomaticSaving`,** one for each open file, says when: after a pause in typing, when another window or app comes to the front, and when its tab is left or closed. What's in the way, such as a conflict, is looked at each time, and it goes on by itself once that's gone.
2. **`prepareToSave`** makes the text as its `.editorconfig` files say, as for any other save. The core's `SaveReason` has what an automatic one leaves alone.
3. **`RunnerClient.saveNow`** saves it with `ifPresent`, so the runner never makes a deleted file again.

## Scratch files

1. **The runner** has each as a document that's in no file, in `documents/scratch.go`. It's always something to lose, so the journal keeps it.
2. **`Runner.scratchFiles`,** in the app, lists them, from the same message as the unsaved files in no project.
3. **`ScratchFiles`** makes, shows, and deletes them, and `ScratchCommands` has their commands. Saving one goes through Save As, which makes it an ordinary file.

## Settings

1. **`Settings`** has how the app looks and behaves, and the shortcuts that were changed. Changing one tells every window. A project's own settings are its runner's, and never go there.
2. **`KeptSettings`** is what's on this device: a copy of the folder's files, the values that are only here, and the changes the folder doesn't have yet. The app reads nothing else.
3. **`SettingsFolder`** gives the folder what's waiting, and brings back what it has, away from the main thread. `SettingsFolderWatcher` says when to.
4. **`SettingsValues`** is one file's settings, with when each was changed. `SettingsConflicts` finds the versions that two devices made at once, and they're put together by those times.

## Themes and fonts

1. **`Themes/`** has Transom's own themes, and the settings folder's `Themes` folder has others. The core's `Theme` works out every color from one, and what a file leaves out comes from Transom's own.
2. **`Themes`,** in the app, has all of them, and which one goes with each of the system's appearances. `EditorTheme` has its colors, ready to draw with.
3. **`FontLibrary`** finds fonts, installed or in the copy of the settings folder's `Fonts` folder. The files are never registered with the system.
4. **`FontSettings`** is the list, in order, with a size, space between lines, and ligatures for each. `EditorFont` is the first one that's here, measured for the layout.

## EditorConfig

The runner finds the `.editorconfig` files that cover a file, and says when they change. The core's `EditorConfig` reads them, since every app needs the same answer. `OpenFile` asks for them, uses their indentation, and makes the text as they say before it's saved.

## Copying files in and out

1. **`FileCopier`** copies between two `CopyEnd`s: `MacFiles`, this Mac's disk, and `RunnerFiles`, a runner's. The same rules cover dragging in, dragging out, pasting, and Save a Copy….
2. **`CopySurvey`** looks at everything first, and refuses any name that isn't one. What's in the way is asked about next, and only then is anything written.
3. **`FileCopies`** has what a project is copying, over a connection that `RunnerClient.connectForCopying()` makes for it alone.
4. **The runner's `files` package** writes beside the place a file is for, puts it there once it's whole, and remembers what was copied together, for undo.

## Updates

1. **`Scripts/release.sh`** builds a release, and signs it and the two feeds in `docs/`. `Scripts/README.md` has the rest.
2. **`AppUpdater`** has Sparkle update the Mac app. `OutdatedRunner` then restarts the runner, as after any other way of replacing the app.
3. **The runner's `updating` package** is `transom update`, for a runner from the tarball. It trades the whole folder for the new one, restarts the service, and puts the old folder back if the new runner can't start.

## Shared code

Move something into `Shared/` only when at least two separate features depend on it, and it still makes sense away from the first. Two pieces of code that happen to look alike aren't a reason.

## Changing a large file

Move related code closer together first. Then pull out small, named collaborators into the same folder. Stop when the original file only puts them together.

## Reference example

No feature has been named yet. When one shows the shape well, name it here and in the root `AGENTS.md`.
