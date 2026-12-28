# Language modules

A folder for each language, holding `module.json`. The runner's tests check every module here.

| Field | What it holds |
| --- | --- |
| `name` | The language's name, as people see it |
| `extensions` | The file extensions that mean this language, without the dot, in lowercase |
| `fileNames` | Whole file names that mean this language, such as `Dockerfile` |

A module needs at least one extension or file name, and no two modules can claim the same one.

Slice [C2](../Plans/HighLevelPlan/12-C2-HighlightingEveryLanguage.md) adds the other languages and their highlighting, and [D1](../Plans/HighLevelPlan/21-D1-TrustAndInstallingTools.md) adds language servers, linters, fixers, and debuggers.
