# Language modules

A folder for each language. The apps' half of a module is here: which files are in the language, how it's highlighted and folded, and what the editor needs to know to edit it. [D1](../Plans/HighLevelPlan/30-D1-TrustAndInstallingTools.md) adds the runner's half: language servers, linters, fixers, and debuggers.

| File | What it holds |
| --- | --- |
| `module.json` | The fields below |
| `highlights.scm` | Which style each piece of the language gets |
| `injections.scm` | Where other languages are inside it, if they can be |
| `folds.scm` | What can be folded |
| `sample.<extension>` | A file with a bit of everything in the language, for the tests |
| `sample.expected` | How the sample should be highlighted |

The apps can't read these when they run, so **`Scripts/embed-languages.py` puts them in the core.** Run it after any change here. The parsers themselves are in [`Grammars/`](../Grammars/README.md).

## module.json

| Field | What it holds |
| --- | --- |
| `name` | The language's name, as people see it |
| `extensions` | The file extensions that mean this language, without the dot, in lowercase |
| `fileNames` | Whole file names that mean this language, in any case. `Dockerfile` also covers `Dockerfile.dev` |
| `interpreters` | The programs that mean this language in a script's first line, without a version, such as `python` |
| `aliases` | Other names for it in Markdown code blocks and comments such as `@lang SQL`. Its folder, name, extensions, and interpreters already count |
| `grammar` | The parser's name: the end of its `tree_sitter_` function |
| `parts` | Parsers that only read parts of this language, each with a folder of queries inside this one |
| `lineComment` | What starts a comment that ends with the line |
| `blockComment` | What starts and ends any other comment |
| `statementEnd` | What every statement ends with. The next line is further in until it comes |
| `brackets` | Each kind of bracket, as a pair. Typing one closes it, and the lines between two are indented |
| `quotes` | What strings start and end with. Typing one closes it |
| `indentAfter` | What makes the next line indented when a line ends with it, apart from an open bracket |
| `indentWords` | The words that start an indented block when a line starts with one, for a language where nothing at the line's end says so |
| `outdentWords` | The words that end an indented block when a line starts with one |
| `blockStarts` | The words that open a block wherever they are in a line, for a language such as Lua, where `f(function()` opens one |
| `blockEnds` | The words that close one. A word that does both, such as `else`, is in each |
| `hasTags` | `true` when it has tags such as HTML's, whose contents are indented |
| `indentationMatters` | `true` when a line's indentation changes what it means, so it's never worked out from the lines above it |

A file that's there to be copied, such as `phpunit.xml.dist`, goes by the rest of its name. The endings are `.dist`, `.example`, `.sample`, and `.template`.

A module needs a `name`, a `grammar`, and at least one extension or file name. No two can claim the same extension or file name.

## Queries

They're [Tree-sitter queries](https://tree-sitter.github.io/tree-sitter/using-parsers/queries/1-syntax.html). A line that says `; include ../other/file.scm` stands for that file.

**Highlighting.** Each capture is named for a style, and an unknown name fails the tests. One that starts with an underscore is only for predicates. A smaller node goes over a larger one around it, and between two of the same size, the later pattern wins. `@plain` takes a style away, as inside `${…}` in a string.

| Style | For | In `sample.expected` |
| --- | --- | --- |
| `plain` | Ordinary text | |
| `keyword` | Reserved words, built-in types, and values such as `true`, `null`, and `this` | `k` |
| `string` | Strings, with their quotes | `s` |
| `escape` | `\n` in a string, `&amp;`, and the special characters of a regular expression | `e` |
| `comment` | Comments | `c` |
| `number` | Numbers, with their units | `n` |
| `constant` | Names in all capitals, enum cases, and fixed values such as CSS's `block` | `C` |
| `type` | Classes, interfaces, and other types | `T` |
| `function` | Functions and methods, where they're made and where they're called | `f` |
| `variable` | Variables | `v` |
| `parameter` | Parameters, where they're made, and argument names | `p` |
| `property` | Members, object keys, and settings | `m` |
| `operator` | Operators | `o` |
| `punctuation` | Brackets, commas, semicolons, and colons | `.` |
| `tag` | HTML and XML tags, and CSS's selectors of them | `<` |
| `attribute` | Their attributes | `a` |
| `namespace` | Namespaces, packages, modules, and labels | `N` |
| `annotation` | What's said about code and isn't run, such as decorators and `#include` | `@` |
| `heading` | Headings, in text such as Markdown | `H` |
| `link` | Addresses | `L` |
| `emphasis`, `strong` | Emphasis | `i`, `b` |
| `code` | Code quoted in text | `` ` `` |

The predicates are `#eq?`, `#any-of?`, `#any-of-ignoring-case?`, and `#match?`, each with a `not-` form, and each comparing a capture with text and never with another capture. `#match?` takes the regular expressions of JavaScript, and is slower than the others.

**Other languages inside.** `@injection.content` captures the text, and the language is either named by `#set! injection.language`, or in the text that `@injection.language` captures. The text's own child nodes, such as a variable in a string, are left out. These change that:

- `#set! injection.only "kind"` takes only the child nodes of that kind.
- `#set! injection.include-children` takes all of the text.
- `#set! injection.after-first-line` leaves out the match's first line, as with the `run: |` over a script in YAML.
- `#set! injection.combined` reads every match in the file as one text, as with the HTML around PHP.
- `#set! injection.keeps-styles` leaves what's around it showing through where the other language has nothing to say. Otherwise its text starts out plain.

**Folding.** `@fold` leaves the last line showing, as with a closing bracket. `@fold.all` hides it, as with Python, where the last line is part of the block. `@fold.body` does too, and starts from the line of the node around it, so an `if` folds without its `else`.

## Samples

`sample.expected` shows each line of the sample, then the style of each of its characters on the line below, as in the table above. Under them are the lines that fold, and any language the sample holds that its parser couldn't read all of. To see a change:

```
Scripts/embed-languages.py
cd Core
swift run CoreTests show ../Languages/php/sample.php    # any file, as sample.expected would have it
swift run CoreTests update php                          # writes php's sample.expected
swift run CoreTests samples php                         # checks it, and again after hundreds of edits
```

Read the difference before keeping it. It's the only thing that says a new version of a parser still reads the language the same way.
