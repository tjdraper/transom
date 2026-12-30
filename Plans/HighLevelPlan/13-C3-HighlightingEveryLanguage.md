# C3. Highlighting every language

**Phase C: The Mac app** · Engine, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The app's half of a language module** (§8): file names and extensions, the grammar and its highlighting rules, folding, comment style, brackets, and indentation.
- **It ships inside the apps.** iOS can't load a grammar as code, and the highlighting rules only work with the grammar they were written for, so the two are never on different versions.
- **Every language in §8,** including languages inside others: PHP and JavaScript in HTML, CSS in HTML, and SQL in PHP strings where marked.
- **A sample file for each language,** with a test of its highlighting, for C13 to theme and later grammar updates to be checked against.
- **Check the apps' size and launch time** with every grammar in.

**Done when:** every language in §8 is highlighted correctly in its sample file on the Mac, and passes the same test on iOS and Linux.

---

## Results

**Every language in §8 is highlighted as expected in its sample file on the Mac, in an iPhone simulator, and on Linux,** and still is after hundreds of random edits that are then undone. The Linux app has no editor yet (G2), so there it's the core's tests that say so.

| | |
| --- | --- |
| A key, in an 11,000-line PHP file | 0.7 ms median, 1.9 ms worst, for the core's part |
| A frame of scrolling | 0.25 ms median, 0.6 ms worst, for the core's part |
| Coloring that PHP file when it opens | 65 ms in the background, and about 150 ms the first time, while its queries are compiled. The text shows before that |
| Launching | About 270 ms, the same as before |
| The Mac app's size | 103 MB for its binary, which is 52 MB for each kind of processor, mostly parsers. The whole app is about 30 MB to download |
| The iPhone and iPad app's size | Not known yet. The app there has no editor, so the parsers are left out of it. Expect about 50 MB more in F2 |

Measured on an M4 Mac, in a Release build, with `swift run -c release Speed <file>` in `Core/`.

## Decisions

- **The parsers are in the repository,** in `Grammars/`, exactly as released. A clone builds without a network, and a parser can't change under its queries. It's 235 MB of generated C, and about 12 MB to download. `Scripts/update-grammars.py` copies and checks them.
- **CSS, SCSS, Less, and Dockerfile use the parsers from `grammar-grove`,** since the better known ones fail on common code, such as maps in SCSS and `COPY --link`. Their hand-written code was read before they were added, and has to be read again before updating them.
- **Twig's parser is under the Mozilla Public License 2.0,** which allows it in an MIT app. Its own files stay under the MPL.
- **The apps have `Languages/` built in,** through `Core/src/Languages/LanguageTable.cpp`, which `Scripts/embed-languages.py` makes and `Scripts/build-and-test.sh` checks.
- **Each language's queries are our own,** written to one list of 23 styles, so the same idea looks the same in every language. The parsers' own queries each use names of their own.
- **`sample.expected` is meant to be read:** each line of the sample, with a letter below each character for its style.
- **A file over 8 MB, or with a line over 32 KB, isn't highlighted** (§6).
- **A file's own language shows first,** and the ones inside it as their queries are ready.
- **The language in the status bar can be changed** for one file, until it's closed. A script with no extension goes by its first line.
- **The colors are only a first choice,** from §10's palette.

## Limits

Some parsers can't read all valid code. What they can't read has less color, or the wrong one, and the lines around it can too:

- **INI:** `Name[de]=`, `key: value`, a key with no value, and `!` comments. One of these can take the color from its whole section.
- **CSS:** `@custom-media`. PostCSS files can use it.
- **Less:** `&:extend(.a) { … }`, where `&` is extended as a selector. `&:extend(.a);` works.
- **Twig:** some newer syntax, such as `...` in an array.
- **Objective-C:** `NS_ENUM` and `NS_ASSUME_NONNULL_BEGIN`. A `.mm` file's C++ isn't read.
- **SQL in a string with variables** is read with the variables left out, so a word beside one can stay plain.
- **A comment that isn't closed yet** isn't a comment until it is.

## For the slices that build on this

- **C4:** a module's `brackets`, `quotes`, `lineComment`, `blockComment`, `indentAfter`, and `outdentWords` are in `Language::info()`, and nothing uses them yet.
- **C7:** `Document::foldEnd` says what can be folded. Fold queries aren't compiled until it's called.
- **C13:** `EditorTheme.color(for:)` gives each `StyleId` its color. `Languages/README.md` says what each is for.
- **G2:** a fragment has its `styles`, and the app runs `ParseJob`s as `BackgroundParsing` does in the Mac app.
