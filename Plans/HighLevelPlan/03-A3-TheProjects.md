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
