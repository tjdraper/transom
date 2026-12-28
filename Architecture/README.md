# Architecture

Transom is organized by what people do with it, such as opening a project or searching it, and not by technical layer. A feature's interface, state, and behavior sit together, so it can be understood and changed by reading a few nearby files.

## The parts

| Folder | What it is | Reached by |
| --- | --- | --- |
| `Runner/` | The `transom` binary, in Go: the runner, and the command that talks to it | Every client, only through the protocol |
| `Core/` | The text editor's logic in C++20: text now, then undo, highlighting, folding, and indentation. It draws nothing | Both apps, directly |
| `Apple/` | The app for Mac, iPad, and iPhone, and `TransomKit`, the protocol's client in Swift | |
| `Linux/` | The app for Linux, in C++20 and Qt 6 Quick, with the protocol's client in `src/Protocol/` | |
| `Protocol/` | The spec, and the fixtures every client tests against | All three clients' tests |
| `Languages/` | A module for each language | The runner, and the apps |
| `Scripts/` | Building, testing, and the Git hooks | |

`Prototype/` is throwaway code from slice A2. Nothing builds on it, and `Scripts/build-and-test.sh` leaves it out.

## Rules between the parts

- **The protocol is the only contract with the runner.** The `transom` command uses it too, and never calls the runner's packages directly.
- **Three clients share fixtures, not code.** A change to the protocol changes the spec and its fixtures first, then the Go, Swift, and C++ clients.
- **The core knows nothing of AppKit, UIKit, Qt, or the network.** Behavior that should be the same on every platform goes there, with its tests.
- **TransomKit holds the protocol's types and client, and nothing else.** It isn't a place for code the app shares with itself. SwiftLint refuses an interface framework in it.

## Inside each part

- **Runner:** `cmd/transom` reads the arguments and hands off to a package in `internal/`, named for what it does.
- **Core:** public headers are in `include/TransomCore/`. Swift reads them too, which rules a few things out: see the root `AGENTS.md`.
- **Apps:** a folder for each feature, with the same name in `Apple/Transom/` and `Linux/src/`, so a feature and its port are easy to find. Add a folder with the slice that needs it, not ahead of time.

## Shared code

Move something into `Shared/` only when at least two separate features depend on it, and it still makes sense away from the first. Two pieces of code that happen to look alike aren't a reason.

## Changing a large file

Move related code closer together first. Then pull out small, named collaborators into the same folder. Stop when the original file only puts them together.

## Reference example

No feature has been named yet. When one shows the shape well, name it here and in the root `AGENTS.md`.
