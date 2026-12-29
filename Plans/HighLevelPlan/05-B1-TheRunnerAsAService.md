# B1. The runner as a service

**Phase B: The runner** · Engine, 1–2 sessions, installed build

References like §3 point to [00-Info.md](00-Info.md).

- **On the Mac,** a LaunchAgent registered by the app with `SMAppService`. **On Linux,** a `systemd --user` service with lingering, installed by `transom runner install`.
- **The Unix socket,** open only to its user, and `transom status`.
- **Its own data folder and port,** so it never clashes with another service.
- **Nothing polls** (§7). Address changes come from netlink on Linux and `SCDynamicStore` on the Mac. A routing socket on the Mac looks simpler, but it reports every failed route lookup, and would wake the runner constantly.
- **macOS asks for access to some folders on the Mac's own screen,** such as Documents and other disks. When access is missing, tell the connected app which folder and where to allow it, so a remote device never sees an unexplained failure.
- **A test for idling:** the runner sits with nothing connected, and the test fails if it wakes more than the Go runtime itself does.
- **Logs** never hold file contents, paths, project names, or keys.

**Done when:** it runs at login on a Mac and a Linux computer, and uses no measurable CPU over an hour with nothing connected.

---

## Progress

- [x] The service, its socket, and `transom status`
- [x] The Mac app registers the runner, and `transom runner install` does on Linux
- [x] Hearing of address changes, on both
- [x] Saying which folder macOS is guarding, and where to allow it
- [x] The test for idling
- [x] Turned on in an installed copy on a Mac, where it says which folder macOS is asking about
- [x] Installed on Linux, where systemd starts it again after it's killed
- [x] Opens a guarded folder on the Mac once it's allowed, without restarting
- [ ] Starts by itself after logging in again on the Mac
- [x] Starts by itself after a restart on Linux, with nobody logged in (B6)
- [x] An hour idle, as installed, on both: no CPU time that `ps` could show, with 267 context switches on the Mac, a few folder listings included, and 120 on Linux

## Decisions

- **The idle test counts context switches,** from outside the process, and compares the runner with a Go program that does nothing. A third program with a 5-second timer has to stand out, or the test fails too. It would miss a timer that fires less often than every 20 seconds.
- **The data folder is always in the same place** (spec §2), and holds the socket and a lock. A second runner refuses to start.
- **The port is 4600.** Nothing uses it until B4, since nothing may listen without TLS.
- **The runner's service sets no umask.** The runner's own files are private by their own modes, and the files it makes in projects need the user's.
- **A Debug build can't turn on the runner,** so it never competes with an installed one.
- **The app looks at whether the runner is on when it comes to the front,** since macOS doesn't announce it, and approving happens in System Settings.
- **macOS holds up whoever opens a folder it's asking about.** After 5 seconds the client hears `needsAccess`, and only one attempt waits for each folder.

## For the slices that build on this

- **B2:** `folders/list` works, as something for folder access to be tried with. It doesn't yet fill in `ignored` or `revision`, and it answers `follow` with `notWatched`. `hasTrash` is always false.
- **B4:** `internal/addresses` says when an address changes, and has nothing using it yet. Watch only while specific addresses are chosen, wait a moment for several changes to arrive together, and use a timer only while listening on one has failed. `runner/status` has no `keyHash`, and always asks for the account password on Linux.
- **B4** also has to refuse with `needsPerson`. No request that needs a person is answered yet.
- **C1:** the Mac app has no connection to its runner yet, so it only shows whether the runner is turned on.
