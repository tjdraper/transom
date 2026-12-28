# The Linux app

Transom for Linux, in C++20 and Qt 6 Quick. The root `AGENTS.md` applies here too, apart from what it says about Swift, Xcode, and the Apple app's colors. This file says what's different. The Mac app sets how features behave, and this app follows Linux's own conventions for how they look.

## Building

- `bin/build` builds the app, the core, and their tests into `build/linux` at the repository's root.
- `bin/test` does that, runs every test with no window, and runs the core's tests again with the address and undefined behavior sanitizers. `Scripts/build-and-test.sh` runs it.
- `bin/run` builds and starts the app, with its log on standard error.
- For a quicker build while working, leave out clang-tidy with `bin/build -DTRANSOM_CLANG_TIDY=OFF`. CMake remembers it, so turn it back on with `bin/build -DTRANSOM_CLANG_TIDY=ON` before finishing.

On Arch, it needs `cmake`, `ninja`, `gcc`, `clang`, `qt6-base`, `qt6-declarative`, and `qt6-wayland`, and for the rest of `Scripts/build-and-test.sh`, `go`, `golangci-lint`, and `python`.

The app's binary is `transom-app`, since `transom` is the runner's.

## Warnings

A warning from the compiler, clang-tidy, clang-format, or qmllint fails the build. The settings are `.clang-tidy` and `.clang-format` at the repository's root, which `Core/` shares, and `src/.qmllint.ini`. Use `transom_strict` on every new target of ours, which turns them on.

Core changes made on a Mac still have to be checked here, since only this build runs clang-tidy and clang-format.

## Layout

- `src/Protocol/` is the protocol's client, as TransomKit is for the Apple app. Nothing else goes there.
- `src/<Feature>/` uses the Apple app's folder names. Tests are in `tests/<Feature>/`.
- C++ owns state and work, in `QObject`s registered with `QML_ELEMENT`. QML owns layout and interaction.
- A folder with a `QML_ELEMENT` in it goes on the include path in `src/CMakeLists.txt`, since Qt's generated code includes headers by their bare names.
- Every string people see goes through `tr()` or `qsTr()`. Text from a file, a project, or a tool is shown with `Text.PlainText`.

## Tests

They use Qt Test and run with `QT_QPA_PLATFORM=offscreen`. They never touch the user's own settings, theme, or keyring.
