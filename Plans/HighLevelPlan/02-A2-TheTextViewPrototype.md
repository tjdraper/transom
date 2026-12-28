# A2. The text view prototype

**Phase A: Foundations** · Engine, 4–6 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

The riskiest part of Transom, so it comes first. The result is a decision and measurements. The code can be thrown away.

- **A small C++20 core:** a text buffer with undo, and Tree-sitter highlighting for PHP that updates only what an edit changed (§3).
- **A text view on each platform over that core:** AppKit on the Mac, UIKit on iPhone, and a Qt 6 Quick item on Omarchy. Each draws its own lines, and only the ones on screen.
- **Try the system's text machinery first on Apple devices.** Compare TextKit 2 with drawing through Core Text, and record which one meets §6.
- **What each view must already do:** typing, selecting by mouse, keyboard, and touch, copy and paste, undo, and smooth scrolling.
- **Build a rough version of each of these on every platform:** wrapping long lines, text entry for languages such as Japanese, VoiceOver reading lines (Orca on Linux), several cursors, folding, and marks in the gutter. Each has forced a rewrite in other editors when left until later.
- **Swift calling C++:** check that building the core for macOS and iOS and calling it from Swift 6 works without copying the text on every keystroke.
- **Measure** with a real 10,000-line PHP file, a 1 MB minified JavaScript file on one line, wrapped and not, and a 100 MB log. Record the numbers here.
- **If a platform misses a target,** try its other way of drawing text first, then drawing glyphs on the GPU. If neither is enough, stop and decide with you before anything is built on it.

**Done when:** a table in this file gives a result for every item above on each platform, the prototype meets §6's typing and scrolling targets on a Mac, an iPhone, and Omarchy, you like how typing feels on each, and the choices for each platform are recorded in this file.
