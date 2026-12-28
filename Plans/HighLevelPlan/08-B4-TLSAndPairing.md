# B4. TLS and pairing

**Phase B: The runner** · Engine, 2 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **TLS 1.3, the pinned key, sign-in, pairing windows, devices, and rate limits,** as §4 has them, with every refusal tested.
- **Proving a person is there:** Touch ID or the password on a Mac, and the account password on Linux through `unix_chkpwd`.
- **A pairing password for accounts without one** (§4). `transom runner install` detects this and asks for a password at an interactive terminal. Only a scrypt hash is kept, `0600`. Changing it needs the old one, and wrong guesses are rate limited.
- **`SECURITY.md` says what that password can't stop:** a program running as you could replace the hash, since you own the file. The account password doesn't have that gap, so it's used whenever there is one.
- **The CLI:** `transom pair`, `transom devices`, and `transom listen`.

**Done when:** one computer pairs with another's runner over Tailscale and is refused after being revoked, and a Linux account with no password pairs with a pairing password and refuses a wrong one.
