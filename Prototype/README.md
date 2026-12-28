# The text view prototype

Throwaway code for slice A2 of the plan. Its results and decisions are in
[`Plans/HighLevelPlan/02-A2-TheTextViewPrototype.md`](../Plans/HighLevelPlan/02-A2-TheTextViewPrototype.md).

- **`Core/`:** the C++20 core: text, undo, cursors, folding, wrapping, and PHP highlighting.
- **`Apple/`:** one app for Mac, iPad, and iPhone, drawing with Core Text.
- **`Linux/`:** the app in Qt 6 Quick.

## Trying it

| What | How |
| --- | --- |
| Test and time the core | `Scripts/test-core.sh` |
| Build the Mac app | `Scripts/build-apple.sh mac`, then open `build/apple/Build/Products/Release/TransomPrototype.app` |
| Make a download for another Mac | `Scripts/package-mac.sh`, which signs, notarizes, and zips it with the samples |
| Run on an iPhone | Copy `Apple/Configuration/Signing.template.xcconfig` to `Signing.local.xcconfig` and fill it in, then run from Xcode |
| Test on an iPhone simulator | `Scripts/test-ios.sh <simulator id>` |
| Build on Linux from a Mac | `Scripts/sync-linux.sh <ssh host>`, then run `~/transom-prototype/build/linux/Linux/transom-prototype <file>` there |
| Measure | Measure, in the Mac app's View menu or the Linux app's ☰ menu, `Scripts/benchmark-mac.sh core-text`, `Scripts/benchmark-mac.sh textkit`, or `Scripts/benchmark-linux.sh <ssh host>`. On an iPhone, copy the files from `build/samples` into the app's folder in Files, and tap Measure |

`Scripts/make-samples.sh` downloads and makes the files it's measured with.

Keys: wrap lines with ⌘L (Ctrl+L on Linux), and fold with ⌘- (Ctrl+-) or by clicking the gutter. Add a cursor with
⌥⇧-click, or with ⇧⌥⌘↑ and ⇧⌥⌘↓ (Alt+Shift+Up and Alt+Shift+Down). It never saves.
