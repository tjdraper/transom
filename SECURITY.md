# Security

## Reporting a vulnerability

Report it privately through [GitHub's vulnerability reporting](https://github.com/tjdraper/transom/security/advisories/new), not in a public issue. Say which version, what an attacker needs (such as network access, a paired device, or a project you open), and what they gain.

Once Transom has releases, fixes go into the next one, and only the latest is supported.

## The trust model

**Transom is still being built.** This is the design every part of it has to meet.

A runner lets a paired device edit files that later run, so pairing a device is as powerful as giving it SSH access. Transom treats every network as the open internet, a VPN such as Tailscale included.

**Connections.** Everything that leaves the computer uses TLS 1.3, with no plain mode. A runner listens only on a Unix socket that only your account can open, until you turn on a network address. A device remembers the runner's key when it pairs, and refuses any other. A changed key means pairing again, never a warning to click past.

**Signing in.** Each device has its own key. Without signing in, a runner answers only a health check, a request for a sign-in challenge, and pairing while a pairing window is open. Failed attempts are rate limited for each address and each device. Any device can be revoked.

**Pairing.** Opening a pairing window needs a person at the computer: Touch ID or your password on a Mac, and your account's password on Linux. An account with no password, such as on a server that only takes SSH keys, uses a pairing password chosen when the runner is installed, of which only a scrypt hash is kept. Reaching the local socket is never enough. The pairing code carries the hash of the runner's key and a token that works once, and expires after about 5 minutes.

**Projects.** Opening a project can run its code, since the settings of tools such as ESLint and PHPStan are programs. Nothing a project names or carries runs until you've trusted it, and changes to the tool settings it shares are asked about again. Reading, editing, highlighting, searching, and Git's change marks work without trust, and run nothing. Only a person answers a question about trust.

**Tools.** Transom asks before downloading a tool, installs only a pinned version checked against a checksum or lockfile, and never runs a package's install scripts.

**Keys.** They're kept in the Keychain or the Secure Enclave on Apple devices, the Secret Service in the Linux app, and files only your account can read for the runner on Linux. Logs never hold a key, a token, a pairing code, a password, a path, or anything from your files.

**Updates.** One key signs every release, and the lists of releases too. The Mac app and `transom update` refuse whatever it didn't sign. The app looks for updates once a day, which a setting turns off. A runner on Linux only looks when someone runs `transom update`, over TLS 1.3.

**Debugging PHP.** Xdebug's connection isn't encrypted. The runner listens for it only while debugging is on, and only accepts it from its own computer and that computer's containers.

## What it doesn't protect

- **Your account on a runner's computer.** Anything running as you there can already read and change your files, and can use the runner's socket, which includes claiming to be a person answering whether to trust a project. Only opening a pairing window needs proof.
- **A pairing password, from a program running as you.** You own the file with its hash, so such a program could put another in its place, and then open a pairing window. Your account's password doesn't have that gap, since only the system can change it, so Transom uses that whenever the account has one it can check.
- **A project you've trusted.** Its tools run as you, with everything your account can do.
