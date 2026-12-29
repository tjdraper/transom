# A3. The projects

**Phase A: Foundations** · Engine, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The folders in §3,** each building something small: `Runner/`, `Core/`, `Apple/` with `TransomKit`, `Linux/`, `Protocol/`, and `Languages/`.
- **`Scripts/build-and-test.sh`,** the pre-commit hook, and `Scripts/install-test-build.sh`.
- **Linters:** golangci-lint, SwiftLint, clang-tidy, clang-format, and qmllint, with zero warnings. `Core/` uses the same clang configs as `Linux/`.
- **`Architecture/README.md` and `Architecture/ReviewChecklist.md`,** and a `Linux/AGENTS.md` for what's different there. The root `AGENTS.md` is already written, so check it against what this slice builds.
- **`SECURITY.md`,** with the trust model from §4.
- **Keeping a public repository clean:** it's public from its first push, which needs only a `LICENSE` and a short README saying Transom is being built. The pre-commit hook here then refuses secrets, team IDs, and any name listed under "Names to keep out" in `Plans/Local.md`, in files and commit messages. Until it exists, check by hand before each push.
- **Signing settings** kept in gitignored files (§12).

**Done when:** the hook refuses a commit with a made-up secret in it, and every part builds and passes its tests with zero warnings, on a Mac for the runner, core, and Apple app, and on Omarchy for the runner, core, and Linux app.

---

## Decisions

- **The core starts with the prototype's text tree** (A2), now safe for ranges past the end of the text, and with the prototype's positions. Undo, highlighting, and folding come with the slices that need them.
- **Swift can't call a C++ method named `end`,** which it takes for an iterator. The core has `endOffset`.
- **clang-format and clang-tidy run only on Linux.** Xcode has no clang-tidy, and its clang-format is a different version. The Mac still builds and tests the core with warnings as errors.
- **SwiftLint runs twice on a Mac:** in the app's build, so Xcode shows its warnings, and by itself over the tests too, since SwiftPM throws its warnings away.
- **The app's binary on Linux is `transom-app`,** since `transom` is the runner's.
- **The app builds without signing settings,** signed for that Mac alone, so anyone can build it from a clone.
- **The first shared fixture** says when an app and a runner of different versions can work together, and which to update. A4 can change it.
- **A language module is a folder with a `module.json`,** which has only the language's name and files so far. C3 and D1 add the rest.
- **The hooks need turning on in each clone,** with `git config core.hooksPath Scripts/hooks`. `Scripts/build-and-test.sh` makes the same check over every file, so it catches what a commit without the hooks let in. Names are only looked for where `Plans/Local.md` exists.
- **The pre-commit hook also refuses untested code.** `Scripts/build-and-test.sh` records what passed on each computer, in `.git/transom-tested`, and skips it until it changes. The hook only looks the record up. Code only the other computer can test goes through with a note.
- **On Linux, `Scripts/install-test-build.sh` has nothing to install yet.** B1 adds the runner's service.
