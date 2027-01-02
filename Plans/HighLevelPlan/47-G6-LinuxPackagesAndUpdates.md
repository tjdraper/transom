# G6. Linux packages and updates

**Phase G: The Linux app** · Engine, 1–2 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **An AppImage for x86_64 and arm64, and an Arch package.** Transom has no web view, so they should be much smaller.
- **Updates:** the AppImage updates itself from a feed signed as C19's are. The Arch package updates through pacman, and says when there's a newer one.
- **One release script** for the Mac, Linux, and the runner's tarball (C19).
- **Opening files** from the file manager, and as the default editor.

- **From C19:** `Scripts/release.sh` and `Scripts/README.md` are where this goes. `Runner/internal/updating` has how a signed feed is checked. Check for Updates… is in the shared list of commands, and the licenses come from `Scripts/write-third-party-notices.py`. A runner that comes with the app or a package is built without a feed, so `transom update` leaves it alone.

**Done when:** one command releases every platform, an installed AppImage updates itself, and the Arch package updates through pacman.
