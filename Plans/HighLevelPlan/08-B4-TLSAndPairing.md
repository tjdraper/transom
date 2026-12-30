# B4. TLS and pairing

**Phase B: The runner** · Engine, 2 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **TLS 1.3, the pinned key, sign-in, pairing windows, devices, and rate limits,** as §4 has them, with every refusal tested.
- **Proving a person is there:** Touch ID or the password on a Mac, and the account password on Linux through `unix_chkpwd`.
- **A pairing password for accounts without one** (§4). `transom runner install` detects this and asks for a password at an interactive terminal. Only a scrypt hash is kept, `0600`. Changing it needs the old one, and wrong guesses are rate limited.
- **`SECURITY.md` says what that password can't stop:** a program running as you could replace the hash, since you own the file. The account password doesn't have that gap, so it's used whenever there is one.
- **The CLI:** `transom pair`, `transom devices`, and `transom listen`.

**Done when:** one computer pairs with another's runner over Tailscale and is refused after being revoked, and a Linux account with no password pairs with a pairing password and refuses a wrong one.

---

## Progress

- [x] TLS, the runner's key, sign-in, pairing windows, devices, and rate limits, with a test for each refusal
- [x] The account password, and the pairing password for accounts without one
- [x] The CLI
- [x] Over Tailscale, a Mac paired with a runner on Linux whose account has no password, and was refused after being revoked
- [x] Accounts with a password, a locked one, and none, on Debian, Ubuntu, Arch, Fedora, and Alpine: each is asked for the right password, and refuses a wrong one
- [x] In an installed copy on a Mac, the runner keeps its key in the Keychain across an update, with no question from macOS
- [x] In the same copy, the question appears on the Mac's own screen, and goes away unanswered after 2 minutes without opening a window
- [x] In the same copy, confirming it opens a pairing window

## Decisions

- **`transom pair <code>` makes this computer a device of another's runner,** since no app can pair yet. `transom runners` lists those runners, and `transom status <runner>` asks one how it is. The command keeps them in a folder of its own, with its keys in the Keychain on a Mac, and in `0600` files on Linux.
- **`transom runner password` changes the pairing password.**
- **`transom listen` takes IP addresses only.** What a name leads to is up to whoever answers for it.
- **The runner asks the system about the account at each pairing,** with `passwd -S`. An account that's given a password later then uses that, whatever pairing password it had. When the system won't say, installing asks for the account's password, and an empty answer means there's none.
- **An account whose password can't be checked,** since `unix_chkpwd` is missing, counts as having none.
- **A runner that can't read its key still serves its own computer.** It never makes a new key in place of one it can't read, since that would lock out every device.
- **An address the computer doesn't have yet is waited for,** using the system's announcements. A timer is used only when nothing would announce the end of what's wrong, such as another program using the port. It waits longer each time, up to 5 minutes.
- **Changing the addresses leaves open connections open.** Revoking a device is what cuts it off.
- **The log never has an address or a device's name.**

## For the slices that build on this

- **B6:** `transom pair` shows the code only as text. A QR code in the terminal would let an iPhone pair with a server that has no screen.
- **C1 and C13:** a client on the Unix socket has to say it's interactive, and send `byPerson`, to change the addresses or open a pairing window. On a Mac, the runner asks its question itself, so the app shows only that it's waiting.
- **D1:** requests that need a person are refused in one place, for any message the protocol marks with `byPerson`, so `question/answer` is covered once it has a handler.
- **`signedIn`, in `connections`, guards everything sent without being asked for.** A new notification to every client has to check it, or it would reach strangers.
