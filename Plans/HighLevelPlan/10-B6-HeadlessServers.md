# B6. Headless servers

**Phase B: The runner** · Engine, 1 session, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **The runner's tarball** for x86_64 and arm64, with the static binary and `Languages/`. Until C17 adds updating, a new one is installed over the old one by hand.
- **Everything over SSH:** install, status, listen addresses, pairing, devices, and uninstalling (§3).
- **Questions for a person** go to a connected device. With none connected, the runner waits, and never assumes yes. D1 asks the first real one, so here it's tested with a made-up question.
- **Lingering can need an administrator** on some servers. Say what to run, instead of failing partway.
- **Running as root** works, with a warning at install, since a paired device could then change anything on the server.

**Done when:** on a Linux server with no desktop, set up only over SSH, the runner installs, starts at boot with nobody logged in, pairs with another computer, and installs over an older copy without losing its pairings.

---

## Progress

- [x] The tarballs, for x86_64 and arm64
- [x] Installing over SSH, as an ordinary account, as root, and through `su`
- [x] Questions for a person, tested with a made-up one
- [x] On Debian 13 and Ubuntu 24.04 servers, x86_64 virtual machines reached only by SSH key: installed, paired with each other, and installed over an older copy with the pairing kept
- [x] After a restart, the Debian one answered the other with nobody logged in
- [x] The arm64 tarball, in a Debian 13 container run by systemd, installs and starts again after a restart

## Decisions

- **The tarball goes in `~/.local/lib/transom`,** with a link in `~/.local/bin`. `Scripts/package-runner.sh` makes the tarballs, and its first lines say how to install one. The old folder is deleted first, so a language module that's gone doesn't stay behind.
- **What needs an administrator comes first.** When an account can't turn on lingering itself, nothing is installed, and the message gives the command to run. Ubuntu's minimal image is one such server.
- **Installing waits until the runner can be reached,** and fails if it can't start. The runner tells systemd when it's ready, with `Type=notify`.
- **Installing refuses a home folder that belongs to another account,** which `sudo` can leave in place.
- **`transom pair` shows a QR code too,** when the terminal is large enough, about 70 columns by 40 rows. Otherwise it says how large it has to be.
- **A question lasts only as long as the runner.** After a restart, what needed the answer asks again, with a new ID, so an old answer never fits a new question.

## For the slices that build on this

- **D1:** `questions.Board`, in `Options.Questions` of `connections`, has `Ask`, which returns the option someone chose, or an error when its context ends. An error is never a yes. Nothing keeps two identical questions from being asked at once.
- **D1:** `Languages/` is beside the binary in the tarball, and nothing reads it yet.
- **C17:** the tarballs don't carry the licenses of the Go modules in the binary, which a published download needs. `transom update` has to replace the whole folder.
