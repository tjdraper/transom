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

---

## Results so far

The code is in [`Prototype/`](../../Prototype/README.md). **Still open:** the iPhone, which waits until one can be connected: measuring it, and whether you like how typing feels on it.

**Accepted:** the Mac, which feels great in your words, and Linux, on its measurements. Listening to VoiceOver and Orca isn't needed for this slice. The text and positions they read were checked on both.

### Choices

| Platform | Choice | Why |
| --- | --- | --- |
| Mac | Core Text, one layer for each row | Meets §6 in every file. TextKit 2 is as fast in ordinary files, but takes 1.7 seconds for a key in a 1 MB line, and has no several cursors or folding of its own |
| iPhone and iPad | The same drawing code, with UIKit's own caret, selection handles, magnifier, and edit menu | Works in the simulator. To be confirmed on an iPhone |
| Linux | Qt Quick's own text nodes, one for each row | Meets §6 in every file, on a 2015 processor |

No platform has needed its own glyph drawing on the GPU.

### What works

| | Mac | iPhone, in the simulator | Linux |
| --- | --- | --- | --- |
| Typing, copy and paste, and undo | Typing and undo tried. Copy and paste are built, not tried | Same | Same |
| Selecting | Mouse and keyboard | Double tap and handles | Mouse and keyboard |
| Smooth scrolling | Yes, at 60 and 120 Hz | Works, not measured | Yes, 60 Hz display |
| Wrapping | Yes | Yes | Yes |
| Japanese | Composing tested through the system's text input calls, not with a real input method | Built, not tried | Composing tested with made-up input events, not with a real input method |
| Screen readers | The accessibility API gives the right text and place for each line | Built, not tried | The same, through AT-SPI |
| Several cursors | Yes | Yes | Yes |
| Folding | Yes | Yes | Yes |
| Gutter marks | Yes | Yes | Yes |

### Speed

Milliseconds of the app's own work in each frame, as median / worst of 120. The budget is 8.3. Fling is 23 rows in each frame, about 1,400 rows a second.

| File | | Mac, Core Text | Mac, TextKit 2 | Linux |
| --- | --- | --- | --- | --- |
| PHP, 9,207 lines | Key | 3.7 / 4.8 | 2.4 / 10.8 | 2.9 / 6.0 |
| | Scroll | 2.2 / 3.4 | 1.5 / 2.6 | 0.4 / 0.9 |
| | Fling | 5.5 / 10.0 | 2.7 / 4.4 | 1.7 / 2.9 |
| | Open | 23 | 23 | 96 |
| PHP, 24,798 lines | Key | 2.6 / 2.9 | 2.0 / 7.8 | 3.2 / 3.8 |
| | Scroll | 1.8 / 2.8 | 1.9 / 3.8 | 0.4 / 0.8 |
| | Fling | 5.2 / 10.0 | 2.7 / 4.4 | 1.4 / 6.1 |
| | Open | 7 | 9 | 17 |
| Minified, 1 MB on one line | Key | 3.9 / 5.2 | **1,672 / 1,691** | 1.6 / 2.7 |
| | Open | 3 | 53 | 35 |
| The same, wrapped | Key | 2.0 / 3.8 | **144 / 148** | 0.6 / 1.0 |
| | Scroll | 1.7 / 2.2 | **88 / 90** | 0.4 / 0.6 |
| | Fling | 5.5 / 20.8 | **88 / 92** | 1.6 / 9.0 |
| | Open | 8 | 128 | 17 |
| Log, 100 MB | Key | 1.7 / 3.1 | 2.5 / 11.7 | 0.6 / 0.8 |
| | Scroll | 1.7 / 2.7 | 2.4 / 4.8 | 0.5 / 0.8 |
| | Fling | 5.0 / 7.8 | 3.8 / 7.1 | 1.7 / 2.8 |
| | Open | 64 | 230 | 109 |
| | Memory | 182 MB | 982 MB | 386 MB |

- **The Mac in the table is an M4, and its display and the Linux one run at 60 Hz.** The times leave out the window server and the GPU.
- **On a 2021 M1 laptop with a 120 Hz display, the Mac app meets §6 at 120 Hz.** Across all four files, wrapped and not, it missed 1 frame of 2,880. The median key is 1.2 to 2.9 ms, and the slowest 5.8. The slowest frame of all took 13.6 ms, in a fast fling through the minified file.
- **With a 60 Hz display also connected, that laptop gave the app only 60 frames a second** on its 120 Hz screen, even when the app did nothing. That's macOS's pacing, not the drawing.
- **TextKit 2 had no highlighting to do,** and ours did. Unwrapped, it was given a fixed width. Finding its own width, it took 116 ms for each frame of scrolling.
- **Launching** to a drawn window with a file open takes about 135 ms on the Mac, and 180 ms on Linux.
- **The first PHP file opened** includes compiling the highlighting query, about 15 ms on the Mac. Later ones don't.
- **Highlighting** a whole file takes 10 ms for the smaller PHP file and 60 ms for the larger, in the background. After an edit, it's part of the key's time above.
- **Where it falls short:** opening the 100 MB log passes 50 ms, though nothing freezes. A fast fling on the Mac sometimes passes 8.3 ms, by up to 2 ms. The first Chinese text to scroll into view cost one frame of 15 to 65 ms, probably loading a font, and missed up to 3 frames.

### Swift calling C++

It works for macOS and iOS in Swift 6, with no wrapper in between. A key copies only the text typed and the rows on screen.

- `SWIFT_SHARED_REFERENCE` makes the document a Swift class. Its retain and release functions must be outside any namespace.
- Swift can't use operators the compiler derives from `<=>`. Write out `==`, and add `<` in Swift.
- A struct holding pointers needs `SWIFT_RETURNS_INDEPENDENT_VALUE` on whatever returns it.
- A C++ exception ends the app, so the core must never let one out.

### For the slices that build on this

- **Text is a tree of small UTF-8 pieces that never change.** Every version is cheap to keep, so undo, highlighting in the background, and saving never copy the file. Keep this for A3's `Core/`.
- **The text is drawn beside the scroll view, not inside it,** relative to what's on screen. Layers risk losing precision millions of points down a long log.
- **Wrapped rows are estimated until they're on screen,** and the scroll position is corrected as they're measured, so text never jumps.
- **A long line is cut into pieces,** and only the ones on screen are shaped.
- **The first edit after composing must take the composed text out first.** Leaving that to each view crashed the Mac's.
- **UIKit's own word finding crosses lines,** so a tap past a line's end landed on a later line. iOS needs our own.
- **`NSCursor.setHiddenUntilMouseMoves` costs several milliseconds.** Calling it for every key took two thirds of a key's time.
- **Qt colors only part of a word when color ranges overlap,** so pass it ranges that don't.
- **Opening a file must stay off the main thread.** macOS's permission prompt for an external drive holds it until it's answered.
- **Qt's warnings go to the system log when there's no terminal.** Set `QT_FORCE_STDERR_LOGGING=1` in scripts, or they're missed.
- **On Linux, a Qt menu opened from a button didn't take the arrow keys** (G3).
- **Still rough:** finding whole characters (C4 should use a proper library, such as utf8proc), a folded block doesn't show that it's folded except in the gutter, and shaping new rows in the background would steady a fast fling (C4).
