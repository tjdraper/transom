# C19. First run, release, and updates

**Phase C: The Mac app** · Mixed, 2 sessions, installed build, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **First run** needs nothing more. Turning on the runner, macOS's permissions, the settings folder, other runners, and opening a project were each built and tried in their own slices.
- **Release:** Developer ID, notarization, Sparkle, and a zip made with `ditto`'s flags that leave out extended attributes.
- **Where updates live:** the feeds are in `docs/`, served by GitHub Pages, and the downloads are attached to GitHub releases. The update signing key never goes in the repository.
- **The Mac's runner** is restarted by the app that replaced its copy, which C8 built. It goes by the code that's running, and not by how the app was replaced, so a Sparkle update needs nothing of its own.
- **The runner's updates:** `transom update` on servers, from a signed feed, restarting the runner without losing unsaved edits.

**Done when:** a notarized build installs on a Mac that has never run Transom, runs its own runner, and updates itself, and a headless server updates its runner.

---

## Progress

- [x] The release script, which [Scripts/README.md](../../Scripts/README.md) describes
- [x] Sparkle in the Mac app: Check for Updates… in the app's menu, and a setting for looking once a day
- [x] `transom update`, and `transom update check`
- [x] The licenses of everything that's shipped, in the About panel and the tarballs
- [x] The update key, in the signing settings
- [x] A rehearsal of two releases, with a made-up key. On a Mac, a copy of the first updated itself to the second, and refused a feed that was changed. In a Debian 13 container run by systemd, the runner updated with an unsaved edit kept, put the old one back when the new one couldn't start, and refused a changed feed
- [ ] **Needs you:** GitHub Pages, and the first release
- [ ] The first release on a Mac that has never run Transom
- [ ] An update from the first release to the second, on a Mac, where its runner restarts, and on a headless server

## Decisions

- **Versions are the year and a number,** such as 2027.1, the same for the app and the runner.
- **Both feeds are signed, and not only the downloads,** so whoever could change the site can't rewrite anything in them. They could still serve an older feed, which hides an update but never installs an older version.
- **The update key is the developer's one Sparkle key,** as Sparkle recommends, and not one for Transom alone.
- **Sparkle shows its own windows,** as in other Mac apps.
- **A server never looks for updates by itself.** Someone runs `transom update`.
- **`transom update` replaces the whole folder,** and refuses when there's anything in it that didn't come with Transom.
- **The version is in `Apple/Configuration/Version.xcconfig`,** which the tests' records leave out, so the release's commit needs no new test run.

## Limits

- **The app can't update itself from where macOS won't let it be replaced,** such as when it's opened in Downloads without being moved. Sparkle says so.
- **A copy from before the first release** has no updates in it, and has to be replaced by hand.

## For the slices that build on this

- **F1:** TestFlight brings updates on iPad and iPhone, so Check for Updates… isn't on them.
- **G6:** see its file.
