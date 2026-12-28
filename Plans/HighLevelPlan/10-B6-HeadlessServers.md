# B6. Headless servers

**Phase B: The runner** · Engine, 1 session, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **The runner's tarball** for x86_64 and arm64, with the static binary and `Languages/`. Until C10 adds updating, a new one is installed over the old one by hand.
- **Everything over SSH:** install, status, listen addresses, pairing, devices, and uninstalling (§3).
- **Questions for a person** go to a connected device. With none connected, the runner waits, and never assumes yes. D1 asks the first real one, so here it's tested with a made-up question.
- **Lingering can need an administrator** on some servers. Say what to run, instead of failing partway.
- **Running as root** works, with a warning at install, since a paired device could then change anything on the server.

**Done when:** on a Linux server with no desktop, set up only over SSH, the runner installs, starts at boot with nobody logged in, pairs with another computer, and installs over an older copy without losing its pairings.
