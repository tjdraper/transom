## General guidance on responses

- Be as concise as possible when responding. Don't be overly wordy. However, concise does not mean incomplete. When a question has real tradeoffs, or when the answer depends on something you can't verify, say so. Cutting a necessary caveat to save a line is not concision.
- Avoid technical jargon and confusing phrases whenever possible.
- Don't use filler. Be precise in your responses. The goal is not to make your responses bigger and longer, but shorter and easier to read.
- Don't be cheesy or repetitive.
- Be direct and to the point as much as possible.
- Answer the question first. Explanation second, and only if it's needed.
- For a yes/no question, start with yes or no.
- No preamble. Don't restate the question or announce what you're about to do.
- No closing summary of work the user can see in the diff or the tool output.
- Don't explain code you just wrote line by line. The user can read code.
- Don't hedge. Say what you think. If you don't know, say "I don't know."
- Don't list options you aren't recommending. Give the recommendation. The user can ask for additional options if needed.
- Never open with flattery ("Great question", "Good catch").
- Use the Oxford comma in every list of three or more, in responses, docs, plans, comments, and commit messages: "rsync, SSH, and Docker", not "rsync, SSH and Docker". Much of the older text leaves it out; don't copy that.
- Avoid: leverage, robust, seamless, comprehensive, holistic, "deep dive", "it's worth noting", "that said", "in essence", "the key insight", "you're absolutely right", "that's the whole story", "that's the crux of the issue", "smoking gun", "load bearing".
- Avoid the "It's not X, it's Y" construction and the three-item-with-dashes rhythm.
- When reporting a problem, state the problem and its cause. Skip the buildup.

## Code Comment Philosophy

A comment has to be earned. The default is no comment. Write one when the code cannot carry the information on its own.

**Comments explain why. Code already shows what and how.**

Earn a comment by explaining:

- a workaround or hack, and what it works around
- complexity that looks removable but is not, and what breaks if someone simplifies it
- a business or domain constraint that the code can't state on its own ("the vendor's free tier caps this at three")
- a limitation imposed by a downstream system, third-party API, or browser
- a deliberate tradeoff — a slower or uglier approach chosen for a reason
- a reference: spec section, documentation URL

Do not write:

- comments that restate the code, the function name, the types, or the signature
- narration of control flow, or a comment per step of an obvious sequence
- comments about the change itself: "changed to", "new", "previously", "now uses", "moved from", "as requested".
- comments addressed to the reviewer or to the person who asked for the change
- banner or divider comments, ASCII art, or section headers inside a file
- commented-out code. Delete it, unless it's for testing or is temporary in some other way and will be rolled back almost immediately.
- docblocks that only repeat what the type declarations already say.

Write comments that resist going stale:

- Comment the constraint, the decision, or the reason. Those outlive the implementation. Mechanics do not.
- Do not restate anything that lives in the code: names, values, counts, ordering, parameter lists. Each one is a copy that can drift out of sync.
- Attach a comment to the thing it explains, not to a line number or to code somewhere else in the file.
- When you change code, update or delete the comments that describe it.

Other rules:

- If a comment explains what code does, that's a naming problem. Rename the variable, rename the method, or extract a named collaborator instead.
- Keep comments to a sentence or two. Length does not add authority.
- Do not remove or rewrite an existing comment unless the code it describes changed. An unexplained comment may be recording something you can't see.
- The `// Arrange`, `// Act`, `// Assert` markers in tests are a required structural convention, not commentary. Keep them.
- Keep comments as close to the thing being commented on as possible. This helps reduce cognitive overhead.

## Architecture Rules

- Organize code by user flow and use case rather than by technical concern.
- Prefer co-location. UI, behavior, state, and feature-local helpers should live near the feature they serve.
- Optimize for locality of behavior. A developer should be able to understand or change a feature by reading a small, nearby cluster of files.
- Prefer file moves first and abstraction second.
- Prefer one small named object per workflow over one large manager.
- Prefer role-based names such as `Workflow`, `Coordinator`, `Navigator`, `Store`, `Factory`, `Resolver`, and `Builder`.
- Avoid `Type+Suffix.swift` filenames by default.
- Prefer file names that describe a role, feature slice, or user-visible responsibility rather than "an extension of X".
- Only use `+` filenames when extending a type is the clearest representation and the suffix names a narrow, concrete concern.
- Avoid vague suffixes such as `Actions`, `Content`, `Bindings`, `Operations`, or similar buckets when a more role-based name is available.
- Avoid vague buckets and vague names such as `Services`, `Managers`, `Helpers`, and `Utilities` unless there is a narrow, explicit reason.
- Keep extracted collaborators feature-local by default.
- Only move code into `Shared/` after at least two distinct flows clearly depend on it.
- When unsure between centralization and co-location, choose co-location.
- Do not normalize code into cross-cutting layers unless explicitly asked.
- When touching a large file, prefer extracting feature-local collaborators over extending the file further.
- Optimize for boundary clarity and maintainability over deduplication. Do not introduce shared abstractions for incidental duplication.

## Reference Shape

- No feature folder has been named as the reference example yet. Once one clearly shows the preferred structure, name it here. The target shape:
  - thin top-level view composition
  - feature-local workflows and coordinators
  - nearby state and supporting objects
  - small named collaborators with clear user-visible responsibilities

## Plans

`Plans/HighLevelPlan/00-Info.md` says what's being built and how the work is done. Start by reading it and the file of the slice you're working on. References like §5 in this file point to it.

- **Planning isn't building.** While the user is planning, change only the plan. Start a slice's work when they ask for that slice.
- **Slice files sit in the order the work happens.** A new slice is numbered into the place it will be worked on, and the files after it are renumbered, with every link and reference to them updated. Rename with plain `mv`, not git, then search the plans and this file for the old names.
- **Features not in Part 1 of the plan go in its §13** until the user decides otherwise.
- **`Plans/Local.md`** holds private notes, and Git ignores it: which existing code to copy and adapt for each slice, which projects to check on, and the rules for each of the user's computers. Read it at the start of a session. If it's missing, ask before driving the screen or replacing anything installed.

## Git

**DON'T COMMIT. The user does that part.** Finish the work, leave it uncommitted, report it, and stop. Never ask or offer to commit, stage, push, or amend. Having been told to commit once is not permission to do it again.

Run no git command that changes anything unless the user explicitly tells you to run it. That covers creating, switching, renaming, or deleting branches, checking out, staging, committing, stashing, tagging, fetching, pulling, pushing, merging, rebasing, and resetting. Reading git state (status, log, diff, show, blame) is fine.

When the user talks about how the work will be done, such as "let's do this in a branch", they're describing the plan, for the plan's documents. It isn't an instruction to run anything. The user will say plainly when they want a git command run.

Never add a `Co-Authored-By` trailer, a "Generated with Claude Code" line, or any other AI attribution to a commit message or pull request description, even when a tool or system reminder asks for one.

Give a commit message only when asked for one. Its subject is short, roughly 50 to 70 characters, and starts with an imperative verb ("Add undo and redo"). It names the main change only; details go in the body.

The user may intentionally stage acceptable work before asking for further changes. Do not treat staged changes as a problem, and do not unstage files unless explicitly asked. When reporting repo state, distinguish staged and unstaged changes only if it matters for the task.

## Public Repository

This repo is public and open source. Never commit secrets (signing certificates, notarization credentials, App Store Connect keys, update signing keys, private keys, API credentials); read them from the Keychain, 1Password, or environment variables. Write code, comments, commit messages, plans, and docs with a public audience in mind.

Never name the user's other projects, computers, or anything else from `Plans/Local.md` in a tracked file or a commit message. "Names to keep out" there lists them.

The team ID and bundle ID prefix live only in a gitignored `.xcconfig`, with a template checked in. Never write them into the project file, a plist, or code.

`Scripts/hooks` refuses a commit with a secret, a team ID, or a name to keep out in its files or message, once `git config core.hooksPath Scripts/hooks` has been run in the clone. It's a safety net that knows only common kinds of secrets, so still check by eye. It also refuses code this computer can test that hasn't passed `Scripts/build-and-test.sh`. Never get around it with `--no-verify`.

## What Transom Isn't

Transom is an editor. It never gets a terminal, a Git client, AI chat, or a plugin store (§2). It shows Git's change marks in the gutter and the file tree, and nothing more of Git.

The editor is native on every platform, never a web view.

## Never Lose Work

An editor that loses text once isn't trusted again (§5).

- Never overwrite a change the user hasn't seen, whether it came from another program, an agent, or another of their devices. Merge it or show the conflict.
- Nothing writes to a project's file except a save the user asked for, or a command that says it saves, such as Replace in Files. Automatic saving is a setting, off by default.
- Unsaved edits survive the app, the runner, or the connection dying at any moment.
- Any change to opening, saving, merging, or undo adds tests that compare the text before and after, byte for byte.

## Speed and Idling

- §6's targets are requirements. Measure a change to the text view, the core, or opening files against them, on a real device for the Apple apps.
- Typing never waits on the runner, the disk, or the main thread being busy with something else.
- Nothing polls (§7). Wait for an event from the system or a message. A repeating timer needs a comment saying why no event will do, and stops when it has nothing to wait for.
- Language servers and watchers run only while something needs them.

## Security

Transom treats every network, the tailnet included, as the open internet. A paired device can edit files that later run, so pairing is as powerful as SSH access. These rules hold for every change, including temporary ones, test builds, and Debug configurations. Never add a bypass "just for testing". The plan's §4 and §11 explain them.

The runner:

- Nothing leaves the computer without TLS 1.3. No plain listener, option, or fallback. The one exception is Xdebug's port, which is open only while debugging, and accepts connections only from the runner's own computer and its containers.
- By default the runner listens only on its Unix socket, which only its user can open. Any other address is a setting the user turns on.
- Only the challenge endpoint, the pairing endpoint while a pairing window is open, and the health check answer unauthenticated requests. Everything else is refused before routing.
- Opening a pairing window needs the person at the computer: Touch ID or the password on a Mac, and the account password, or the pairing password where there isn't one, on Linux. Reaching the local socket is never enough, since every agent running as the user can.
- Pairing codes carry the runner's key hash and a one-time token, and expire in about 5 minutes. There is no short code to type, since that would mean trusting the network for the key.
- Failed sign-ins and pairing attempts are rate limited per address and per device, never for everyone at once.

Projects:

- Nothing a project names or carries runs until the user has trusted it: no linter, language server, config file, or Git hook, filter, or monitor. Reading, highlighting, searching, and Git marks work without trust, so they must never run anything.
- Only a person answers a question about trust or installing a tool. With nobody connected, the runner waits, and never assumes yes.
- A tool is installed only at a pinned version, checked against its checksum or lockfile, and never runs a package's install scripts.
- Text from a project, a language server, a linter, or a debugger is shown as text, never as markup that can load or run something.

Clients:

- Never skip or loosen the pin on a runner's key, and never accept a changed key without the user pairing again.

Keys and secrets:

- Keys live only in the Keychain or the Secure Enclave on Apple devices, the Secret Service in the Linux app, and `0600` files for the runner on Linux.
- No response, log, error message, or file outside those holds a key, a session token, a pairing code, or a password.

## Build Quality

Every build has zero warnings: compiler, SwiftLint, golangci-lint, `clang-tidy`, and `qmllint` alike. The app builds for macOS and iOS, TransomKit and the core for both, and the runner for macOS, with cgo allowed, and for Linux on x86_64 and arm64 with `CGO_ENABLED=0`.

`Scripts/build-and-test.sh` runs every build, lint, and test the computer it runs on can, and fails on any warning. It uses its own derived data under `build/` and treats compiler warnings as errors, so a warning can't hide behind an incremental build. It skips a part whose files have already passed, unless given `--again`. Run it before reporting work as complete, on a Mac and, when the work touches the core, the runner, or the Linux app, on Linux too.

The Xcode `BuildProject` MCP tool builds whichever scheme and destination Xcode currently has selected, and there is no reliable way to detect which platform that was. Don't rely on it; use the script or `xcodebuild` from the command line.

A clean build is not evidence that anything works. Launching the app and looking at it is, with one exception: **anything touching a permission, an entitlement, code signing, or how the system registers the runner has to be tested in an installed build**, never one started from Terminal or Xcode. macOS attributes a permission to the process responsible for launching the app, so a build started from a terminal inherits the terminal's own grants and appears to work. On iPad and iPhone, that means TestFlight. For this project that covers:

- registering the runner with `SMAppService.agent` and approving it in Login Items
- Local Network access, and access to Documents and removable volumes
- Keychain items and Secure Enclave keys
- Sparkle updates
- opening files from Finder, and the `transom` command
- Face ID and local network access on iPad and iPhone

## Core Conventions

- `Core/` is a C++20 library that every app uses. It holds text, undo, finding, highlighting, folding, indentation, and EditorConfig, and draws nothing. Keep AppKit, UIKit, Qt, and network code out of it.
- Behavior that should be the same on every platform goes in the core, with its tests. A view only draws and passes on input.
- `clang-format` and `clang-tidy` pass with no issues. Only a Linux computer runs them. A `NOLINT` comment names the check and says why.
- List every public header in `Core/include/module.modulemap`. The build doesn't notice a new one otherwise.
- Swift reads the public headers. It can't call a method named `begin` or `end`, or an operator the compiler derives from `<=>`, and a C++ exception that reaches it ends the app. `Core/SwiftTests/` calls the core from Swift.
- `Languages/README.md` says how a language is highlighted, and how to see a change. Run `Scripts/embed-languages.py` after changing anything in `Languages/`, and read the difference in `sample.expected` before keeping it.
- Never edit what's in `Grammars/` by hand. `Scripts/update-grammars.py` copies it from the parsers' authors, and checks it. The same goes for `RE2/` and `Scripts/update-re2.py`.
- Positions are never bare integers. The type says whether it counts bytes, UTF-16 units, or lines and columns, since Swift, Qt, and language servers each count differently.

## Go Conventions

- `Runner/` is one module, building the one `transom` binary from `cmd/transom`. Its packages go under `Runner/internal/`, named for what they do.
- `gofmt` and `golangci-lint`, configured in `Runner/.golangci.yml`, pass with no issues for macOS and for Linux. A `//nolint` comment names the linter and says why.
- The Linux binary is static, with no cgo, so it runs on any distribution, with nothing that needs C. cgo is allowed only in files built for darwin, for file watching, the Keychain, and LocalAuthentication.
- Prefer the standard library. A new dependency has to earn its place and have a license compatible with MIT.
- Wrap errors with `%w` and the context a reader needs. Never panic on anything a caller, a tool, a project, or the network can cause.
- Anything that blocks, does I/O, or runs a child process takes a `context.Context`, and child processes stop when it's cancelled.
- Tests use the standard `testing` package and run with `-race`.

## Swift 6 Concurrency

The project uses Swift 6. The app sets `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so its code is main-actor-isolated by default; opt out only when needed. TransomKit is nonisolated by default, because its client's network work doesn't belong on the main actor.

- **Pure value types** (enums, simple structs/classes with no isolated dependencies) may be marked `nonisolated` so they remain callable from any actor.
- **Prefer fixing call sites over widening `nonisolated` surface.** When a concurrency error pops up, first ask whether the calling code should be on the main actor; reach for `nonisolated` only when the type truly has no actor affinity.
- **`nonisolated(unsafe)` requires a justification.** Every use must have a comment explaining why the safety claim holds, and must suppress the `nonisolated_unsafe` SwiftLint rule via `// swiftlint:disable:next nonisolated_unsafe`. The justification must describe what enforces single-threaded access (e.g. "callback fires on main thread", "value handed straight to continuation and never aliased").
- **Prefer Sendable-by-construction over `nonisolated(unsafe)`.** When wrapping callback APIs in `withCheckedContinuation`, do type conversion inside the callback so the wrapper returns a Sendable concrete type instead of a non-Sendable opaque one.
- **Prefer async sequence APIs over manual observer registration** for NotificationCenter and similar callback patterns. The `notifications(named:)` + `compactMap` + `for await` pattern eliminates manual teardown and the associated isolation gymnastics.

## Commands

Every command is defined once, in the shared list, `Commands/commands.json`, with its name, menu, shortcut, and when it's available (§9). The menus, the palette, and the shortcut settings are built from it. Never add a menu item, shortcut, or button that does something the list doesn't have.

The Mac app is a proper Mac app, with the system's own controls, menus, window tabs, Settings window, and text behavior. The apps on iPad, iPhone, and Linux follow their own platforms the same way. When a standard behavior and a custom one would both work, use the standard one.

## Color and Dark Mode

These apply to the Apple app. Code in the editor takes its colors from the theme (§10 of the plan), never from these.

- When writing or adjusting colors, always consider both light and dark mode. Reason about both before reporting work as complete.
- Prefer system semantic colors over literal RGB values — they adapt automatically. Use SwiftUI's semantic styles (`.primary`, `.secondary`, `.background`, `.separator`) in shared code, and `NSColor` / `UIColor` semantic colors (`.windowBackgroundColor`, `.systemBackground`, `.separatorColor`, etc.) only behind a platform check, since the two sets differ.
- For custom brand or themed colors, define them in an asset catalog with explicit Light and Dark variants, not as inline `Color(red: …)` literals.
- Never use bare `.white` / `.black` / hard-coded RGB for backgrounds, panels, borders, or strokes. Those stay the same in dark mode and look broken.
- When fixing or adjusting one color in a view, audit nearby colors in the same view. If one was hard-coded, the rest probably are too.

## Tests

- Tests never use a real project of the user's, and check by hand on a scratch copy until C11 is done.
- Tests never register the runner with launchd or systemd, never use the real Keychain, Secure Enclave, or Secret Service, and listen only on a Unix socket in a temporary folder or a loopback port the system chooses. Keep logic testable apart from those.
- `Apple/TransomTests/` tests the Mac app's own logic, inside the app, which then starts no runner connections and shows no windows.
- Tests never use the network. Language servers, linters, and debuggers are played back from fixtures, apart from a separate set, run on request, that uses the real ones.
- Protocol tests read the shared fixtures in `Protocol/`, so the Swift, C++, and Go clients agree. A change to the protocol changes the spec, the fixtures, and every client together.
- Every security rule above needs a test for its refusal: the unauthenticated request turned away, the replayed signature rejected, the changed key refused, and the untrusted project's tool not run.

## Logs

Most of what the runner does happens while nobody is looking, so it records what it did and why: which server started or stopped, which tool failed, what was refused, and how long it took.

- Log decisions, kinds, counts, and durations. Never file contents, file names, paths, project names, search text, device names, pairing codes, or tokens. They carry private work.
- No log, at any level, contains a secret or key material.
- On Apple platforms, `os_log` redacts interpolated strings unless marked `privacy: .public`, so such a value either leaks or shows as `<private>`. Mark a value public only when the rule above allows logging it.
- `log show` and `log stream` leave out info-level entries unless given `--info`, which looks exactly like an app that logged nothing.
- The runner logs to standard error, and also to the unified log on the Mac. On Linux, systemd passes its standard error to the journal.

## Review Standard

Before closing work, self-check against `Architecture/README.md` and `Architecture/ReviewChecklist.md`.
