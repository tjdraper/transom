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
