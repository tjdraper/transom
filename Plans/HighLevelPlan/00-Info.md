# Transom: High-Level Plan

Transom is a native code editor for Mac, iPad, iPhone, and Linux. A runner on each computer holds the projects, and the app connects to it from the same computer or any other device. This file holds what's being built and how the work is done. Each slice of work has its own file, numbered in order. Start every session by reading this file and the slice's file.

---

## Checklist

Check off a slice here when its "done when" is true.

### Phase A: Foundations

- [x] [A1. App icon](01-A1-AppIcon.md): UI, 1 session, needs you
- [ ] [A2. The text view prototype](02-A2-TheTextViewPrototype.md): Engine, 4–6 sessions, needs you
- [x] [A3. The projects](03-A3-TheProjects.md): Engine, 1–2 sessions
- [x] [A4. The Transom protocol](04-A4-TheTransomProtocol.md): Engine, 2–3 sessions, needs you

### Phase B: The runner

- [ ] [B1. The runner as a service](05-B1-TheRunnerAsAService.md): Engine, 1–2 sessions, installed build
- [x] [B2. Projects, files, and watching](06-B2-ProjectsFilesAndWatching.md): Engine, 2–3 sessions
- [x] [B3. Open documents](07-B3-OpenDocuments.md): Engine, 3–4 sessions
- [x] [B4. TLS and pairing](08-B4-TLSAndPairing.md): Engine, 2 sessions, needs you
- [x] [B5. File and text search](09-B5-FileAndTextSearch.md): Engine, 1 session
- [x] [B6. Headless servers](10-B6-HeadlessServers.md): Engine, 1 session, needs you

### Phase C: The Mac app

- [x] [C1. Windows, the file tree, tabs, and the status bar](11-C1-WindowsTreeTabsAndStatusBar.md): UI, 2–3 sessions
- [x] [C2. Project tabs, file tabs, and split editors](12-C2-ProjectTabsFileTabsAndSplitEditors.md): UI, 2–3 sessions
- [x] [C3. Highlighting every language](13-C3-HighlightingEveryLanguage.md): Engine, 1–2 sessions
- [ ] [C4. Editing](14-C4-Editing.md): UI, 3 sessions
- [x] [C5. Very large files](15-C5-VeryLargeFiles.md): Engine, 2 sessions
- [x] [C6. Dragging files in and out](16-C6-DraggingFilesInAndOut.md): Mixed, 1–2 sessions
- [x] [C7. Find, folding, and display](17-C7-FindFoldingAndDisplay.md): UI, 2 sessions
- [x] [C8. Git marks and images](18-C8-GitMarksAndImages.md): UI, 1 session
- [x] [C9. Change marks in the file tree](19-C9-ChangeMarksInTheFileTree.md): Mixed, 1–2 sessions
- [x] [C10. Commands, menus, shortcuts, and the command palette](20-C10-CommandsMenusAndThePalette.md): UI, 1–2 sessions
- [x] [C11. Files changed by other programs](21-C11-FilesChangedByOtherPrograms.md): Mixed, 1–2 sessions
- [ ] [C12. Quick open and project-wide search and replace](22-C12-QuickOpenAndProjectSearch.md): UI, 1–2 sessions, needs you
- [x] [C13. Themes](23-C13-Themes.md): UI, 1 session, needs you
- [x] [C14. Settings](24-C14-Settings.md): UI, 1–2 sessions, needs you
- [x] [C15. Opening files from outside Transom](25-C15-OpeningFilesFromOutside.md): Mixed, 1–2 sessions, installed build
- [ ] [C16. Markdown preview](26-C16-MarkdownPreview.md): UI, 4–5 sessions, needs you
- [ ] [C17. Automatic saving](27-C17-AutomaticSaving.md): Mixed, 1 session, needs you
- [x] [C18. Lua highlighting](28-C18-LuaHighlighting.md): Engine, 1 session
- [ ] [C19. First run, release, and updates](29-C19-FirstRunReleaseAndUpdates.md): Mixed, 2 sessions, installed build, needs you

### Phase D: Languages

- [ ] [D1. Trust and installing tools](30-D1-TrustAndInstallingTools.md): Engine, 2–3 sessions
- [ ] [D2. Running tools in containers](31-D2-RunningToolsInContainers.md): Engine, 2 sessions
- [ ] [D3. Language servers and navigation](32-D3-LanguageServersAndNavigation.md): Mixed, 3–4 sessions, needs you
- [ ] [D4. Completion, hover, rename, and quick fixes](33-D4-CompletionHoverRenameAndQuickFixes.md): UI, 2–3 sessions
- [ ] [D5. Linters and fixers, with the problems list](34-D5-LintersFixersAndProblems.md): Mixed, 2–3 sessions
- [ ] [D6. The other languages](35-D6-TheOtherLanguages.md): Engine, 2–3 sessions
- [ ] [D7. The Lua language server](36-D7-LuaLanguageServer.md): Engine, 1 session

### Phase E: Debugging

- [ ] [E1. The debugger, with Xdebug in Docker](37-E1-TheDebuggerWithXdebug.md): Mixed, 3–4 sessions
- [ ] [E2. Next.js and Node in Docker](38-E2-NextJSAndNode.md): Mixed, 1–2 sessions

### Phase F: iPad and iPhone

- [ ] [F1. First TestFlight build](39-F1-FirstTestFlightBuild.md): Engine, 1 session, needs you
- [ ] [F2. Transom on iPad](40-F2-TransomOnIPad.md): UI, 2–3 sessions, TestFlight
- [ ] [F3. Transom on iPhone](41-F3-TransomOnIPhone.md): UI, 2 sessions, TestFlight

### Phase G: The Linux app

- [ ] [G1. The Linux app, runners, and pairing](42-G1-TheLinuxAppRunnersAndPairing.md): Mixed, 1–2 sessions
- [ ] [G2. The Linux tree, tabs, and editor](43-G2-TheLinuxTreeTabsAndEditor.md): UI, 4 sessions
- [ ] [G3. Linux commands, search, and themes](44-G3-LinuxCommandsSearchAndThemes.md): UI, 4–5 sessions, needs you
- [ ] [G4. Languages and linting on Linux](45-G4-LanguagesAndLintingOnLinux.md): UI, 2 sessions
- [ ] [G5. Debugging in the Linux app](46-G5-DebuggingOnLinux.md): UI, 1–2 sessions
- [ ] [G6. Linux packages and updates](47-G6-LinuxPackagesAndUpdates.md): Engine, 1–2 sessions, needs you

### Phase H: Open source

- [ ] [H1. README and a guide to language modules](48-H1-READMEAndModulesGuide.md): Mixed, 1–2 sessions, needs you

### Phase I: Additions

- [ ] [I1. Debugging code in the browser](49-I1-DebuggingCodeInTheBrowser.md): Mixed, 2 sessions
- [ ] [I2. Following Omarchy's theme](50-I2-FollowingOmarchysTheme.md): UI, 1 session, needs you

G1 to G4 can start once D5 is done, in parallel with E and F. G5 needs E2.

---

## Milestones

| Milestone | What you can do | Slices |
| --- | --- | --- |
| M1. It feels right | See the icon in the Dock, and type in the prototype on a Mac, an iPhone, and Omarchy | A1–A2 |
| M2. A runner anywhere | Run the runner on a Mac, a Linux desktop, and a headless server, and pair with each | A3–A4, B1–B6 |
| M3. An editor | Edit projects on any runner from the Mac app, with search, the palette, themes, and Markdown previews | C1–C19 |
| M4. An IDE | Navigate, complete, rename, lint, and fix | D1–D7 |
| M5. Debugging | Debug PHP and Next.js in Docker | E1–E2 |
| M6. iPad and iPhone | Use Transom from TestFlight | F1–F3 |
| M7. Linux | Use the Linux app on Omarchy | G1–G6 |
| M8. Open source | Install or build Transom from its README, and write a language module for it | H1 |
| M9. Additions | Debug code in the browser, and match Omarchy's theme | I1–I2 |

---

# Part 1: What we're building

## §1. The pieces

- **The runner** stays on in the background on a Mac or Linux computer, including a server with no desktop (§3). It owns files, search, language servers, linters, and debuggers.
- **The app** runs natively on macOS, iPadOS, iOS, and Linux. It reaches its own computer's runner over a Unix socket, and pairs with others over the LAN or a VPN such as Tailscale.
- **The `transom` command** is the runner, and also opens files in the app: `transom path/to/file.php:42`.
- **A language module** describes one language: its grammar, language server, linters, fixers, and debugger (§8).
- **A project** is a folder on a runner's computer. Projects can contain sub-projects with their own settings.

## §2. What Transom isn't

No terminal, Git client, AI chat, or plugin store. Other apps already do the first three well. Transom shows Git change marks in the gutter and the file tree, and nothing more of Git.

## §3. Architecture

- **`Runner/`:** one Go module, building the `transom` binary. Static on Linux. cgo is allowed on the Mac, where file watching, the Keychain, and LocalAuthentication need it.
- **`Core/`:** a C++20 library used by every app: the text buffer, undo, edits, Tree-sitter highlighting, folding, indentation, and EditorConfig. It draws nothing.
- **`Apple/`:** one app for Mac, iPad, and iPhone, with AppKit and UIKit text views over `Core/`, and `TransomKit`, the protocol's client.
- **`Linux/`:** the app in C++20 and Qt 6 Quick, with its own text view over `Core/`.
- **`Protocol/`:** the spec, and the JSON fixtures every client tests against.
- **`Languages/`:** the language modules.

The editor is never a web view.

**Headless servers.** The runner never needs a desktop, or the app on the same computer:

- **Its own download:** a tarball for x86_64 and arm64 with the static `transom` binary and the language modules, separate from the app. It updates with `transom update` (C19), and so never by itself.
- **Everything can be set up over SSH:** installing, choosing listen addresses, pairing, listing and revoking devices, and checking status.
- **It starts at boot** as a `systemd --user` service with lingering, with its keys in `0600` files, since a server has no unlocked keyring.
- **Questions go to the app.** Trusting a project (§4) and downloading a tool (§8) are asked on the connected device, never on the server's screen.
- **Small servers:** language servers have a memory limit for each runner (D3). When one can't run, the status bar says so, and editing, highlighting, and search still work.
- **What a server can't do:** Swift projects that need Xcode still need a runner on a Mac.

## §4. The network, pairing, and security

TLS 1.3 only, a pinned runner key, no listen addresses by default, a QR code or long code to pair, a person present to open a pairing window, and any device revocable.

- **Pairing is as powerful as SSH access,** since a paired device can edit files that later run.
- **On a Linux account with no password,** such as on a cloud server that only takes SSH keys, installing the runner asks you to choose a pairing password, and keeps only its hash. Opening a pairing window there asks for it (B4).
- **Opening a project can run its code.** ESLint configs and PHPStan extensions are programs. Transom asks before running anything a project names or carries, and asks again when the settings a project shares change (D1). Until then, a project can be read, edited, highlighted, and searched, with Git marks read in a way that runs nothing (B2).

## §5. Open documents

- **Typing never waits on the runner.** The app edits its own copy, and sends changes in the background.
- **The runner keeps unsaved edits** on disk in its own data folder. They survive a crash and appear on your other devices. While disconnected, the app keeps them itself and sends them on reconnecting.
- **When another program changes an open file:**
  - With no unsaved edits, the tab reloads in place, keeping the cursor, scroll position, and folds. Undo can go back past the reload.
  - With unsaved edits in different lines, both sets of changes are merged.
  - With unsaved edits to the same lines, neither is thrown away. A bar over the editor offers Compare, Keep Mine, and Use the File's. Compare shows both side by side, to choose change by change.
- **Edits made on two devices while one was disconnected** follow the same rules: merged, or shown as a conflict. Neither is ever dropped silently.
- **You save, not the editor.** Saving automatically is a setting, off by default (C17). Keeping unsaved edits (above) never touches the project's file.
- **⌘S saves only the file being edited,** as in other Mac apps. ⌥⌘S is Save All, for every unsaved file of the project, open or not. The status bar counts them, lists the ones that aren't open, and can save them all. ⇧⌘S is Save As.
- **Scratch files** are text in no file. The runner keeps them as it keeps unsaved edits, so they come back after quitting, a restart, or a crash, on every device. Closing one keeps it, unless it's empty. ⌘S asks where to save it, and it's an ordinary file from then on. It never counts as unsaved.
- **Changes across many files** follow PHPStorm. Rename and Move leave every file they change unsaved, open or not, until each is saved, or all of them with ⌥⌘S. Replace in Files saves the files it changes straight away. Each is previewed first, applied to every file or none, and undone as one step.
- **Saving never overwrites a change you haven't seen.** The runner refuses a save based on an old version of the file.

## §6. Speed

To be checked by A2 on real devices, then enforced by tests where possible:

- A keystroke is on screen by the next frame, 8 ms at 120 Hz.
- Scrolling drops no frames.
- A file on the same computer opens in under 50 ms.
- The app launches to a usable window in under 500 ms.
- Huge and minified files open without freezing, with highlighting and language features turned off past a limit.
- **No fixed limit on a file's size.** A file that Sublime Text can open and edit on the same computer, Transom can too. The only ceiling comes from the memory of the computers that hold the file, the runner's and the app's, and going past it says so, with the numbers. Over 250 MB, it asks before opening.
- **An edit costs what was changed, and not the size of the file,** in the app, in the runner, and on both disks.

## §7. An idle runner

- **Nothing polls.** The runner waits for events: file changes from the system, address changes from the system, and messages from clients.
- **Language servers start when a file needs them,** and stop after a period with no open file using them. Their indexes are kept on disk.
- **With no app connected,** watching stops, and the runner catches up when one connects.
- **Ignored folders,** such as `vendor` and `node_modules`:
  - They show in the tree, dimmed, and their files open normally.
  - Language servers read them, so going to a definition in a package works.
  - Search leaves them out unless you include them.
  - Changes inside them are noticed only for open files, folders expanded in the tree, and package installs, which the runner sees through files such as `vendor/composer/installed.json`.

## §8. Languages, linters, and fixers

**Languages:**

- Web: JavaScript, TypeScript, JSX, TSX, HTML, CSS, PostCSS, SCSS, Less, PHP, and Twig
- Apple: Swift and Objective-C
- Systems: Go, C, C++, QML, and CMake
- Scripts: sh, Bash, Zsh, fish, Python, and Lua
- Data and config: JSON, YAML, TOML, XML, INI, `.env`, Dockerfile, SQL, and Markdown

**Linters and fixers** (a star marks one that fixes): ESLint\*, Biome\*, Stylelint\*, PHPCS with PHPCBF\*, PHPStan, Psalm\*, SwiftLint\*, golangci-lint\*, clang-tidy\*, clang-format\*, qmllint, ShellCheck, Hadolint, Ruff\*, Prettier\*, and PHP-CS-Fixer\*.

- **A module has two halves.** The app's half has the grammar, highlighting, and indentation, and ships with the app, since iOS can't load code (C3). The runner's half describes the language server, linters, fixers, and debugger (D1). Adding a tool that uses one of the standard output formats needs only a manifest. A few, such as ESLint, need code to run quickly.
- **The nearest config wins,** searching up from the file to the project's root. The tool runs from that config's folder, using that sub-project's own copy, such as its `vendor/bin/phpstan`.
- **Each tool's own rules for combining configs are followed.** `.editorconfig` files combine up to one marked `root = true`, with the nearest winning.
- **Fast linters run as you type, and slow ones on save.** PHPStan is slow.
- **Fixing** runs on the file by command, or on save when the project turns that on.
- **Tools a project doesn't carry** are installed by the runner when first needed, after asking, at a pinned version (D1).
- **Where tools run** is a setting for each sub-project: on the runner's computer, which is the default, with a chosen version of PHP or Node, or in a named container there with its paths mapped (D2). Language servers always run on the runner's computer.

First choices for language servers: PHPantom for PHP, Transom's own copy of TypeScript 7 for every project, SourceKit-LSP, gopls, clangd, and lua-language-server. D3 tests PHPantom against PHPStorm on real projects before settling.

## §9. The interface

- **The window:** a collapsible file tree on the left, file tabs and the editor on the right, and the status bar below.
- **Two levels of tabs:** a project's window can be a tab beside other projects', using macOS's own window tabs. Inside it, each file is a tab in Transom's own bar.
- **A project has one window, ever.** A file tab dragged out gets a window with no tree, which can be moved and closed by itself, and closes when the project does.
- **Split editors:** the editor's side of the window can be split right or down, each part with its own tabs. The same file can be open in more than one, sharing its text and undo, with a cursor and scroll position in each.
- **Breadcrumbs:** a thin bar above each editor with the file's path in the project, and then where the cursor is in the code. Each part can be clicked for what's beside it.
- **Previews:** an SVG or a Markdown file can show its code, its preview, or both side by side. The two sides of a Markdown file scroll together, and its preview can be edited too (C16).
- **The status bar:** line and column, language, tabs or spaces, encoding, line endings, linting, indexing, problems, and the runner when it isn't this computer. Each item can be clicked to change or open it.
- **One list of commands.** Each command is defined once, with its name, menu, shortcut, and when it's available. The menus, the command palette, and the shortcut settings are all made from that list, so none can fall behind.
- **The command palette** runs any command, finds it by any part of its name, and shows its shortcut. It opens with ⌘P and ⇧⌘P, and Ctrl+P and Ctrl+Shift+P on Linux.
- **A Mac-assed Mac app:** every command is in the menu bar with a shortcut where one makes sense. Unavailable commands are dimmed, not hidden. It uses the system's own window tabs for projects, Settings window, text shortcuts, Services, and Open Recent, supports VoiceOver, and restores its windows.
- **The app's settings are files in a folder you choose,** such as one in iCloud Drive or Dropbox, so several devices can share them. Each device is pointed at it once, and without a choice, they stay on the device.
  - The folder has settings for how the app looks and behaves, shortcuts, and themes, as JSON that a person can read, and font files (§10). Shortcuts are kept apart for Apple devices and Linux.
  - Keys, paired runners, trust, open windows, and a project's settings never go in it.
  - Any setting can be given a value of its own on one device, such as a larger font.
- **On iPad,** the same commands fill the menu bar and the ⌘-hold list. **On Linux,** they're in an application menu and the palette.
- **Shortcuts start from PHPStorm's,** from its macOS keymap on Apple devices and its Linux keymap on Linux, and can be changed. These differ:
  - The system's own always win: ⌘Q, ⌘H, ⌘M, and ⌘O for Open. Go to Class has no shortcut of its own.
  - ⌘S saves the file being edited, ⌥⌘S saves all, and ⇧⌘S is Save As.
  - ⌥⌘N is New Scratch File, since ⇧⌘N, which PHPStorm has for it, is New Folder.
  - ⌘P is the palette, so Parameter Info has no shortcut, and shows by itself while typing a call.
  - Your own PHPStorm changes are the defaults here: ⌥R for Rename, with ⇧F6 also working, ⇧⌥⌘M for Move, ⇧⌥⌘↑ and ⇧⌥⌘↓ to add a cursor above or below, and ⇧⌥⌘O for recent projects.
- **iPhone and narrow iPad windows:** the file tree is the first screen, a file opens over it, and open files are in a switcher in the title. A row above the keyboard has Tab, arrows, brackets, and undo. A long press offers the definition and callers.

## §10. Themes

- **Transom Light and Transom Dark,** following the system's appearance:

| | Transom Light | Transom Dark |
| --- | --- | --- |
| Background | `#FAF9F5` | `#1F1F1E` |
| Text | `#3D3929` | `#C9C7BC` |
| Cursor | `#C96442` | `#D17455` |
| Red | `#A8324A` | `#EE8A8C` |
| Green | `#527238` | `#A8B97F` |
| Yellow | `#8F5D16` | `#E0A85C` |
| Orange (the palette's blue) | `#AE4F2C` | `#D57A5B` |
| Purple | `#8A4F70` | `#C49BB8` |
| Teal | `#38705F` | `#86B5A6` |
| Gray | `#6E6D68` | `#918E86` |

  C13 made these easier to read than the palette they come from. Every color that code has stands out from the background by at least 4.5 to 1.

- **Selections** use a light tint of the cursor's color, since the palette's solid orange would hide highlighting.
- **The editor's fonts** are a setting (§9): a list in order of preference, each with its own size, space between lines, and ligatures. A device uses the first one it has. Only monospaced fonts are offered: those installed on the device, and those in the settings folder's `Fonts` folder, which every device then has.
- **On Omarchy,** a setting to follow its current theme comes last (I2).

## §11. Debugging

- **The Debug Adapter Protocol,** with existing adapters for Xdebug and Node.
- **Xdebug** connects out from the container to port 9003. The runner listens there only while debugging is on, and only for the runner's own computer and its containers, since that connection isn't encrypted. This is the one exception to §4, and has nothing to do with pairing.
- **Node** is attached to at the port the container publishes. A Next.js server has more than one process to attach to.
- **Paths are mapped** with the same setting as §8's containers, filled in from the Compose file's volumes where possible.

## §12. Open source

MIT, in a repository that's public from the start. Update feeds are served from GitHub Pages, and downloads are attached to GitHub releases (C19). Secrets, team IDs, and signing settings never go in the repository. Bundled parts need licenses compatible with MIT. Tools with others, such as ShellCheck (GPL), are downloaded and run as separate programs.

## §13. Later

- Debugging Swift, C++, Go, and Python
- Running tests from the gutter
- Lists of call and type hierarchies
- Running `transom <file>` over SSH on a server to open the file in the app on your own computer
- Bonjour for finding runners on the LAN
- PHPStorm's Move Statement (⇧⌘↑ and ⇧⌘↓) and Extend Selection (⌥↑)

## §14. Open questions

- [x] What happens to files changed by Rename and Replace in Files: PHPStorm's rules, from its public source. Rename saves nothing by itself, and Replace in Files saves straight away (§5)
- [x] Who gets the iPad and iPhone builds: only your own devices, through TestFlight. Others build their own
- [x] Whether to save automatically: only as a setting, off by default (§5, C17)
- [x] What ⌘O does: Open, never Go to Class (§9)
- [x] The rest of your PHPStorm shortcuts: §9 has them all
- [x] How to prove a person is present when pairing a server whose account has no password: a pairing password chosen when the runner is installed (§4, B4)
- [ ] Whether PHPantom finds enough in your projects to replace PHPStorm (D3).
- [ ] Which bridge gives SourceKit-LSP the settings of an Xcode project (D6).
- [ ] Whether TypeScript 7's language server covers everything D3 and D4 need, and checks older projects closely enough (D3).
- [x] Where update feeds and downloads live: GitHub Pages and GitHub releases, from a repository that's public from the start (§12, C19)

---

# Part 2: How the work is done

- **One slice for each session** where it fits, in the order of the files. A slice added later is numbered into its place, and the files after it move along, links included.
- **Kinds:** **Engine** is mostly code and tests. **UI** is built with you. **Mixed** is an engine part, then a UI part. **Installed build** means it's checked in an installed copy, never one run from Xcode or Terminal. **TestFlight** means it's checked on a real iPad or iPhone. **Needs you** means steps only you can take.
- **A slice is done when its "done when" is true,** its tests pass with zero warnings, it's checked off above, and its decisions are written in its file.
- **The apps have the same features.** A slice that adds one to the Mac app also adds it to the plans for Linux, iPad, and iPhone, done each platform's own way. One that a platform can't have is named in its slice, with the reason.
- **Apple work happens on a Mac and Linux work on Omarchy.** The runner and core are checked on both.
- **Checking by hand uses scratch copies** of projects until C11 is done. After that, your real ones are fine.
- **`Plans/Local.md` holds notes for this computer,** and Git ignores it: which existing code to copy and adapt for each slice, and which computers and projects to check on. Read it at the start of a session, if it's there. Nothing in it goes in the plan, code, comments, or commit messages.
- **Features not in Part 1 go in §13** until you decide otherwise.
