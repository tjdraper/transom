# C3. Highlighting every language

**Phase C: The Mac app** · Engine, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The app's half of a language module** (§8): file names and extensions, the grammar and its highlighting rules, folding, comment style, brackets, and indentation.
- **It ships inside the apps.** iOS can't load a grammar as code, and the highlighting rules only work with the grammar they were written for, so the two are never on different versions.
- **Every language in §8,** including languages inside others: PHP and JavaScript in HTML, CSS in HTML, and SQL in PHP strings where marked.
- **A sample file for each language,** with a test of its highlighting, for C10 to theme and later grammar updates to be checked against.
- **Check the apps' size and launch time** with every grammar in.

**Done when:** every language in §8 is highlighted correctly in its sample file on the Mac, and passes the same test on iOS and Linux.
