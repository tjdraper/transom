# The Transom protocol

Version 1. The runner, TransomKit, the Linux app, and the `transom` command all speak this, and their tests read the fixtures in `fixtures/` (§17). A change to the protocol changes this file and the fixtures first, then every client.

"The plan" is [Plans/HighLevelPlan/00-Info.md](../Plans/HighLevelPlan/00-Info.md). Other § references are to this file.

## 1. Conventions

- **Messages are JSON-RPC 2.0.** A request has an `id`, a `method`, and `params`. A response has the request's `id`, and a `result` or an `error`. A notification has a `method` and `params`, and no `id`. Every message has `"jsonrpc": "2.0"`, which the examples here and the fixtures leave out.
- **The client sends requests, and one notification, `cancel`** (§3). The runner sends responses and notifications, and never a request. When it needs a person's answer, it sends a notification, and the answer comes as a request (§14).
- **Request IDs** are integers from 0 to 2^53, chosen by the client, and never reused on a connection.
- **Unknown fields and unknown notifications are ignored.** An unknown request gets `methodNotFound`.
- **Names are camelCase,** and so are string values that name a kind or a state.
- **Paths are absolute,** and spelled as the file system spells them. Times are RFC 3339 in UTC. Keys, signatures, hashes, and a file's bytes are standard base64 with padding.
- **IDs and revisions the runner makes are opaque.** A client only compares them. A document's `version` is the exception: it's an integer, and a later one is higher.
- **A `result` is `{}`** unless this file says otherwise. In `params`, `true` or `false` that's left out means `false`. An `error` inside a result has the same shape as any other (§16).
- **Order:** requests about one document are handled in the order they were sent, and everything about it arrives in the order it happened, answers included. Requests with one `uploadId` are handled in order too (§8). An answer comes before the notifications its request causes on the same connection, except for search results (§12), marks (§13), and a refused save (§10). Nothing else is promised, so the runner can send a small answer ahead of a large one.

## 2. Framing

The same framing runs over the Unix socket and inside TLS 1.3.

- **A message is a 4-byte length,** unsigned and big-endian, then that many bytes of UTF-8 holding one JSON object.
- **The most a message can hold** is 16 MiB, or 64 KiB on a TLS connection that hasn't signed in.
- **The receiver checks the length before reading further.** When it's zero or over the limit, or the body isn't one JSON object in valid UTF-8, it closes the connection without answering. The same goes for an escaped surrogate with no partner, which isn't Unicode text.
- **The sender never sends a message over the limit.** A folder, a file, or a set of changes that can't fit is refused or split, as each section says.
- **The Unix socket** can be opened only by its user. The runner also asks the system which user is connecting, and closes a connection from any other before reading from it.
- **The socket's path** is `~/Library/Application Support/Transom/Runner/runner.sock` on a Mac, and `~/.local/state/transom/runner/runner.sock` on Linux. `XDG_STATE_HOME` doesn't move it, since a runner started by systemd and a client started from a shell can have different ones.

## 3. Connecting

The first message is `hello`, or `health`. The runner closes a connection that starts with anything else.

```json
{"id": 1, "method": "hello", "params": {
  "protocol": {"version": 1, "oldest": 1},
  "features": [],
  "client": {"kind": "app", "version": "1.0", "platform": "macOS"},
  "interactive": true
}}
{"id": 1, "result": {
  "protocol": {"version": 1, "oldest": 1},
  "features": [],
  "signedIn": true,
  "runner": {"name": "Desk", "version": "1.0", "platform": "linux"}
}}
```

- **`protocol`** is the version each side speaks, and the oldest it still understands. Both compare them by the same rule, in `fixtures/versions.json`. When they can work together, they use the lower `version`. When they can't, the runner closes the connection after answering, and the app says which one to update.
- **The framing, `hello`, and its answer never change shape,** in any version, so two sides that can't work together can always find that out.
- **`features`** names additions within a version. One is used only when both sides list it. Version 1 has none.
- **`client.kind`** is `app` or `command`. **`interactive`** is false when nobody can answer a question at this client, such as the command run without a terminal.
- **`signedIn`** is true on the Unix socket, where being the same user is the check. Over TLS it's false, the answer leaves out `runner`, and has a `nonce` to sign in with (§4).

**Staying connected.** Nothing is sent just to keep a connection open. The runner turns on TCP keepalive, which the system does without waking it, and so notices a device that vanished. `ping` answers `{}`. A client sends one after waking or changing networks, and reconnects if it gets no answer within 5 seconds. It also sends one when another request has gone 10 seconds unanswered. Nothing runs while no answer is due.

**Cancelling.** The client sends `cancel` with the `id` of a request, as `{"method": "cancel", "params": {"id": 7}}`. The runner stops the work, throws away any results it hasn't sent, and answers the request with `cancelled`. If the work had already finished, its result arrives as usual. Edits, saves, and file operations can't be cancelled.

**Closing.** `connection/closing` comes just before the runner closes a connection itself, with a `reason`: `revoked`, `runnerStopping`, or `tooSlow`, when more than 64 MiB is waiting for the client to take. The client reconnects, except after `revoked`.

**Reconnecting** starts over with `hello`. The client then lists its open folders again (§8) and reopens its documents (§9), giving what it already has, so only what changed is sent.

## 4. Signing in

Only TLS connections sign in. The runner's certificate is self-signed, and the client pins the SHA-256 of its public key, learned by pairing (§5). It ignores the certificate's chain, name, and dates. When the key doesn't match, it closes the connection before sending anything. TLS session resumption and early data are turned off, so every connection checks the pin. The certificate doesn't name the computer.

Keys are P-256. A public key is in its uncompressed X9.63 form, 65 bytes, and a key hash is the SHA-256 of exactly those. A signature is ECDSA with SHA-256 in DER form, which is what the Secure Enclave makes.

`hello` answers with a `nonce` of 32 random bytes. The device signs these lines, joined with `\n`, with none at the end:

```text
transom-sign-in-v1
<the runner's key hash, base64>
<deviceId>
<nonce, base64>
```

```json
{"id": 2, "method": "auth/signIn", "params": {"deviceId": "d_2kq7", "signature": "MEUCIQ…"}}
{"id": 2, "result": {"runner": {"name": "Desk", "version": "1.0", "platform": "linux"}}}
```

- **A nonce works once,** on the connection it was sent on. After one failure, the runner answers `signInFailed` and closes the connection.
- **The connection stays signed in until it closes.** There are no session tokens, so there are none to steal. Every connection signs again, in the same round trip a token would take, so the key can't be one that asks for Face ID each time.
- **`signInFailed` is the same** whether the device is unknown, revoked, or signed wrongly. For an unknown device, the runner still checks the signature, against a made-up key, so the time taken doesn't tell either.
- **Before signing in,** the runner answers only `hello`, `health`, `auth/signIn`, and `pairing/pair`. Anything else gets `unauthenticated`, without its parameters being read. A connection has 30 seconds to sign in from when it's accepted. Each address can have at most 8 that haven't, and there can be 64 in all, with the oldest, of that address or of all, closed to make room. An IPv6 address counts by its /64, here and below.
- **Failures are limited** for each address and each device ID, known or not. After 5 in 15 minutes, the next gets `rateLimited`, with `data.retryAfter` in seconds, until the oldest is 15 minutes old, and the runner closes the connection. **A paired device's good signature is always accepted,** limit or not, since many devices can share an address, and nobody should be able to lock one out. The runner keeps a bounded number of these counts, and drops the oldest.
- **`health` answers `{}`** and nothing more.

## 5. Pairing and devices

**Pairing:**

1. **Someone at the runner's computer opens a window** with `pairing/open`, which works only on the Unix socket and needs proof that a person is there (below). It answers with a `pairingId`, the `code`, and `expiresAt`, 5 minutes later. Only one window is open at a time: once a new one has its proof, it closes the first. With no listen address, it's refused with `notListening`.
2. **The code** is `transom-pair-1.` and then base64url, without padding, of a JSON object: the runner's `name`, its `addresses` as `host:port`, its `keyHash`, a one-time `token` of 32 random bytes, and `expiresAt`. It's shown as a QR code and as text to copy.
3. **The new device connects** to an address in the code, checks the runner's key against `keyHash` before sending anything, and sends `hello`. It then sends `pairing/pair`, with the `token`, its `device` (`name`, `kind`, and `platform`), and its `publicKey`. It gets back a `deviceId`, and signs in on the same connection.
4. **Whoever opened the window gets `pairing/completed`,** with the `pairingId` and the `device`. The window closes when it's used, when it expires, on `pairing/close`, or when the connection that opened it closes.

A wrong, used, or expired token gets `pairingRefused`, and so does pairing with no window open. Both count as failures (§4), and an address past the limit can't pair, even with a good token. The `name`, `kind`, and `platform` each have 1 to 100 characters, all of them printable. A device that gets those or its key wrong gets `invalidParams`, and can try again with the same token.

**Proof that a person is there** goes in `presence`. `runner/status` says which kind a runner wants (§6):

| `presence.kind` | Where | What happens |
| --- | --- | --- |
| `system` | A Mac | The runner asks for Touch ID or the account password on its own screen |
| `accountPassword` | Linux | The client asks for the account password and sends it as `password` |
| `pairingPassword` | Linux, on an account with no password, or one nothing there can check | The same, with the password chosen at install |

A failed proof gets `presenceFailed`, and so does any kind but the one the runner wants. The runner looks at the account each time, so one that's given a password later wants that from then on. On a Mac, the question goes away after 2 minutes, or when the request is cancelled. Wrong passwords share one limit, 5 in 15 minutes, past which even the right one gets `rateLimited`. `pairing/setPassword`, with `old` and `new`, changes the pairing password, within the same limit. It works only on the Unix socket, and only when there's a password to change: `transom runner install` sets the first one itself, at a terminal. Without one, both requests get `notFound`. A new one has at least 8 characters, and at most 512 bytes. A paired device can't open a window from elsewhere.

**Devices:** `devices/list` answers with `devices`, each with a `deviceId`, `name`, `kind`, `platform`, `pairedAt`, `lastSeenAt`, and `current`, true for the one asking. `devices/revoke`, with `deviceId`, takes effect at once: the device's connections get `connection/closing` with `revoked`, and close.

## 6. The runner

- **`runner/status`** answers with `runner` (as in `hello`), its `keyHash`, `home`, the user's home folder, `presence` (§5), `listeners`, and `hasTrash` (§8).
- **`runner/setListeners`,** with `addresses`, replaces the addresses the runner listens on. An empty list, the default, leaves only the Unix socket. Each is an IP address and a port, such as `100.64.0.2:4600` or `[2001:db8::2]:4600`, with `0.0.0.0` or `[::]` for every address of that kind. The port is 4600 unless the person chooses another. It needs a person (§14), and is answered once each address is open or has failed. Connections that are already open stay open.
- **Each listener** has its `address`, a `state` of `listening` or `failed`, and a `reason` when it failed, as a sentence to show. One that failed is opened later by itself, such as when the computer gets that address.
- **When the runner can't read its own key,** `keyHash` is empty, and every listener has failed.

## 7. Projects

A project is a folder on the runner's computer: `{"projectId", "path", "name", "openedAt", "state"}`. `state` is `ready`, `missing`, or `needsAccess` (§16). It also has `notWatched`, as a folder does (§8), while it's open and the runner can't watch all of it. Followed folders are still watched then.

- **`projects/list`** answers with `projects`, the most recently opened first.
- **`projects/add`,** with `path`, answers with the `project`, which is the existing one when there is one. Its `path` is the folder's real one, after any symlinks.
- **`projects/remove`,** with `projectId`, forgets it, and never touches its files. It's refused with `hasUnsavedEdits` while any of its files have some.
- **`projects/open`,** with `projectId`, starts watching it for this connection, and answers with the `project` and its `unsaved` files, as `documents/listUnsaved` does (§10). **`projects/close`** stops. A project whose `state` is `needsAccess` isn't watched, so the client opens it again once it's allowed.
- **`projects/changed`** goes to every signed-in connection, with the whole list, when it changes.

A connection watches only the projects it has opened, and the runner watches only what some connection does.

## 8. Folders and files

**Listing.** `folders/list` takes `folders`, each with a `path` and, when the client has listed it before, the `revision` it got then. It answers with `folders` in the same order:

```json
{"path": "/home/sam/shop/src", "revision": "r_81", "entries": [
  {"name": "Cart.php", "kind": "file", "ignored": false},
  {"name": "vendor", "kind": "folder", "ignored": true}
]}
```

- **A folder too large for one message** gets `unreadable`, with the reason `tooLarge`.
- **A `revision` depends only on what's listed,** so it still tells whether a folder changed after the runner restarts. That's how a client that was away learns what changed: it opens its projects and lists its folders again.
- **`ignored`** is by Git's rules, from the `.gitignore` files at every level, the repository's own excludes, and the user's. `.git` is ignored too. A file that's committed all the same can still say `ignored`.
- **A folder that hasn't changed** has `"unchanged": true` in place of `entries`. One that can't be listed has an `error` (§16), and the others are still answered.
- **`kind`** is `file`, `folder`, or `other`, such as a socket. A symlink has the kind of what it leads to, and `"link": true`. One that leads nowhere, or back to a folder it's in, is `other`.
- **A name that isn't valid UTF-8** can't be sent exactly, so it has replacement characters and `"unusable": true`. It's shown, and can't be opened.
- **With `"follow": true`,** the client gets **`folders/changed`** with the `paths` of followed folders whose entries change, and lists again the ones it's showing. A followed folder that can no longer be listed is named once, and then no longer followed. When thousands change at once, that's still one notification. `folders/unfollow`, with `paths`, stops. Another listing of the same folder that is cancelled, or that came without `follow`, changes nothing about that. Followed folders are watched even when they're ignored (§7 of the plan).
- **When a folder can't be watched,** such as past Linux's limit, the answer has `"notWatched"` with a `reason`, `tooMany` or `unavailable`, and for `tooMany` the name of the `setting` to raise.

The folder picker for adding a project uses the same request, without `follow`.

**Changing.** None of these ever replaces something that's there, unless it's told to with `replace` (below): they're refused with `alreadyExists`. That includes a path whose file is missing but still has unsaved edits. A rename that changes only a name's case is allowed.

- **`files/create`,** with `path` and `kind`, `file`, `folder`, or `link`, makes any folders missing above it. A link has a `target`, which is kept exactly as it's given, wherever it leads.
- **`files/move`,** with `from` and `to`, renames or moves. Open documents and unsaved edits follow it.
- **`files/duplicate`,** with `from` and `to`, copies what's on disk.
- **`files/delete`,** with `paths`, moves them to the trash. It answers with `files` in the same order, each with an `error` if it's still there. A runner with no trash refuses with `noTrash`, and the client asks the person before sending `"permanently": true`. A single file gets `noTrash` when only its disk has none. The user's home folder, and any folder it's in, get `invalidParams`. Unsaved edits to a deleted file are kept (§9).

**Bytes,** for images and other files that aren't text: `files/read`, with `path`, `offset`, and `length` of at most 1 MiB, answers with `data`, the file's `size`, and its `revision`. Later requests give that `revision`, and get `outOfDate` if the file has changed since.

### Copying files in and out

A client copies on a connection of its own, so a large file never holds up what someone types or opens. Closing that connection is how it stops: nothing half-written is left, and what's already in place stays.

**Looking.** `files/look`, with `path`, answers with what's there, and with a folder's `entries`, for a client to copy:

```json
{"kind": "folder", "revision": "r_91", "entries": [
  {"name": "Cart.php", "kind": "file", "revision": "r_92", "size": 1204, "modifiedAt": "2026-03-01T09:30:00Z"},
  {"name": "deploy", "kind": "file", "revision": "r_93", "size": 88, "modifiedAt": "2026-03-01T09:30:00Z", "executable": true},
  {"name": "latest", "kind": "link", "revision": "r_94", "target": "../releases/7"}
]}
```

- **`kind`** is `file`, `folder`, `link`, or `other`. Links aren't followed, unlike in `folders/list`.
- **Everything in the folder is there,** ignored or not. A name or a link's target that isn't valid UTF-8 has replacement characters and `"unusable": true`, and can't be copied. An entry that can't be looked at has an `error`.
- **`"unsaved": true`,** beside `kind`, says that the file, or one in the folder, has unsaved edits.
- **A folder too large for one message** gets `unreadable`, with the reason `tooLarge`.
- **The client never trusts a name.** One that's empty, `.`, or `..`, or that has a `/` or a zero byte, isn't copied, so nothing lands outside the folder the person chose.

The bytes come from `files/read`, with the `revision` that `files/look` gave. On `outOfDate`, the client looks again and starts that file over, so a copy is never part one version and part another.

**Sending.** `files/send` takes a piece of a file, and `files/put` puts the file in place once all of it is there:

```json
{"id": 7, "method": "files/send", "params": {"uploadId": "up_1", "folder": "/home/sam/shop", "offset": 0, "data": "iVBORw=="}}
{"id": 7, "result": {}}
{"id": 8, "method": "files/put", "params": {"uploadId": "up_1", "path": "/home/sam/shop/logo.png", "size": 4, "modifiedAt": "2026-03-01T09:30:00Z", "groupId": "g_4"}}
{"id": 8, "result": {}}
```

- **`uploadId`** is random, chosen by the client, and means something only on its connection.
- **`data`** is at most 1 MiB. Pieces go in order, and one at another `offset` than where the last ended gets `invalidParams`. One at 0 starts the file over, for when it changed while the client read it. An empty file is one empty piece.
- **The runner writes them to a file of its own** in `folder`, which has to be there already. Its name starts with `.transom-`, and `folders/list`, `files/look`, and searches leave it out. It's deleted when the connection closes, or when the runner next starts.
- **`files/put`** needs a `path` directly in that `folder`, and the `size` of the whole file, and gets `invalidParams` when that isn't what arrived. `executable` and `modifiedAt` can be left out. A refused one can be sent again, with another `path` or `replace`.

**What the copying requests share.** `files/put`, `files/create`, and `files/duplicate` also take these:

- **`replace`** is the `revision` of what's at the path, as `files/look` gave it when the person chose to replace it. It goes to the trash first. If something else is there by now, that's `outOfDate`, and nothing changes. A file with unsaved edits, or a folder with one in it, gets `hasUnsavedEdits`.
- **`"permanently": true`** replaces a file or a link without the trash, after the client has asked. Otherwise a runner with no trash refuses with `noTrash`. A folder is never replaced that way.
- **`groupId`** is random, chosen by the client, and the same for everything copied at once.

**Undoing.** `files/undoAdding`, with `groupId`, moves what was added to the trash, and puts back what it replaced. It answers with `files`, as `files/delete` does, for each thing that was copied by itself, and not for what's in a copied folder.

- **One that changed since** is left alone, with an `outOfDate` error, and so is a folder with anything in it added, changed, or gone. One with unsaved edits gets `hasUnsavedEdits`.
- **When what was replaced is no longer in the trash,** that's `notFound`, and what's there stays.
- **A runner with no trash** refuses with `noTrash`, and the client asks before sending `"permanently": true`.
- **What replaced something permanently** isn't undone. The runner keeps the last 20 groups until it stops, and any other gets `notFound`.

**EditorConfig.** `editorConfig/read`, with the `path` of a file, which needn't exist, answers with `files`: the `.editorconfig` in the file's folder and in each folder above it, up to the file system's root, nearest first. The client parses them.

```json
{"files": [{"path": "/home/sam/shop/.editorconfig", "text": "root = true\n"}]}
```

- **Some are left out,** without a refusal: ones that are missing, can't be read, aren't ordinary files, aren't text, or are over 256 KiB. When together they're over 2 MiB, the ones that don't fit are left out too.
- **On a Mac,** one is also left out when reading it could make macOS ask about a folder that the file itself isn't in, such as a link into Documents.
- **`editorConfig/changed`,** with `projectId`, comes when the text of one appears, changes, or goes, in a folder between an asked file's folder and the project's root, both included. The client asks again. It comes only for files asked about in a project the connection has open. Folders above the project's root aren't watched. After reconnecting, the client asks again too.

**Marks in the file tree.** For each followed folder (§8) in a project the connection has open, the runner compares the project's files with the last commit, and sends **`git/marked`**:

```json
{"folders": [{"path": "/home/sam/shop", "changed": ["src"], "new": ["notes.txt"]}]}
```

- **`changed` and `new` are names directly in the folder.** They're the files that `git status` lists: `changed` for one that's in the last commit, and `new` for one that isn't. Before the first commit, every file is new. A name that isn't valid UTF-8 is as it is in the listing.
- **A folder is in one of them** when anything in it is, at any depth. It's `changed` when any of that is, and when a committed file is gone from it. So is a submodule at another commit than the one that's committed.
- **It replaces what was sent for the folder before.** It comes after each listing with `follow`, even when nothing is marked, and then whenever the marks change. Before the first comparison has finished, it comes once that has.
- **Each repository in a project is compared with its own last commit.** What's ignored, in no repository, or in a repository that can't be read has no marks.
- **The runner never runs anything a repository names** here either. What Git would convert as it checks a file out, such as line endings or Git LFS, isn't a change. It can't undo any other filter, so a file that has one is `changed` once its size or time isn't the one in Git's index.
- **Nothing is compared** in a project none of whose folders are followed.

## 9. Open documents

The runner holds one document for each open file. Every connection that opens the file shares it. Its **text** is Unicode, and everything counts it in **bytes of UTF-8**, whatever the file's own encoding is. An offset is never inside a code point. A line ends with `\n`, so a text has one more line than it has of those.

### Opening

```json
{"id": 9, "method": "document/open", "params": {"path": "/home/sam/shop/notes.txt"}}
{"id": 9, "result": {
  "documentId": "doc_4", "version": 1,
  "size": 14, "lines": 4, "text": "one\ntwo\nthree\n",
  "state": {
    "path": "/home/sam/shop/notes.txt", "file": "present", "writable": true,
    "encoding": "utf-8", "unsaved": false, "conflicts": []
  }
}}
```

- **`text` is the start of the document,** up to 256 KiB. When `size` is more than that, the client asks for the rest with **`document/read`**, giving `documentId`, `version`, `offset`, and `length`, at most 1 MiB. It answers with the `offset` where the piece starts, its `text`, the document's `size`, and `line`, the number of newlines before it. A piece starts and ends between code points, each time at the nearest one before what was asked for, so pieces asked for one after another always meet. The runner keeps that version until the connection has read all of it or closes the document.
- **Pieces can be asked for in any order and several at once,** so a client can start where the cursor was, or go on where someone scrolled to. With `line` in place of `offset`, counted from 0, the piece starts where that line does.
- **`size` and `lines` say from the start how long the document will be,** so a client can leave room for all of it, show which lines are still to come, and never move what's on screen as they arrive.
- **What a client asks for next** is the first line on screen that hasn't arrived, if any, by its `line`, and it waits for that before asking for more. Otherwise it's what comes after the last piece, up to the next part it has, and at the end, the first part that's missing, with at most 3 requests unanswered.
- **The document can be read, but not edited, until all of it has arrived.** A client ignores changes from elsewhere until then, and catches up with an empty edit (below).
- **`state.path`** is the real file, after any symlinks. Two paths to one file give the same document.
- **`encoding`** is `utf-8`, `utf-8-bom`, `utf-16le`, `utf-16be`, or `latin-1`. The runner takes a byte order mark first, then UTF-8 if the bytes are valid, then Latin-1. The mark isn't part of the text. A file is refused with `notText` when it isn't UTF-16 and holds a zero byte, or when writing its text back wouldn't give the same bytes.
- **Line endings are part of the text,** exactly as they are in the file.
- **No file is too large by itself.** The runner refuses one only when holding it wouldn't leave its computer enough memory for everything else, with `unreadable` and the reason `tooLarge`. A client can give `largest`, the most bytes it would open without asking a person, or the most its own computer can hold. A larger file isn't read, and gets the reason `overLargest`. Both have the file's `size` in `data`, and `tooLarge` has `largest`, the most the runner can take now.
- **`document/close`,** with `documentId`, stops this connection following it. Unsaved edits stay.

### Versions and changes

**Every text the runner gives or accepts has a version.** A version always means the same text, for as long as the `documentId` lasts. **A file keeps its `documentId`** after everyone closes it, across restarts, and after the runner drops its older versions. So a new one always means the runner lost its data. When a client names a version higher than any the runner made, or its `hash` isn't that version's (below), the runner's data came from an older copy, and it gives the document a new `documentId` then too.

**Changes** are a list of `{"start", "end", "text"}`, each replacing the bytes from `start` up to `end`. All of them count in the text before any of them is made. They're in order and don't overlap, though they can touch, and two at the same place are made in the list's order.

### Editing

```json
{"id": 10, "method": "document/edit", "params": {
  "documentId": "doc_4", "version": 1, "editId": "e_7f3a",
  "changes": [{"start": 3, "end": 3, "text": "!"}]
}}
{"id": 10, "result": {"version": 2, "state": {"…": "…"}}}
```

- **`version`** in the request is the text the changes were made to. In the answer, it's the client's own text with the changes made.
- **The runner answers once the edit, its ID, and its version are flushed to disk** in its own data folder. An answered edit survives the runner being killed, and a power cut.
- **A client has one edit waiting for an answer at a time,** for each document. What's typed meanwhile goes in the next one, made to the version in the answer. Typing itself never waits.
- **The client keeps what hasn't been answered on its own disk too,** connected or not, since the app can be killed at any moment. It removes that only when it's answered, or when a person throws it away, and never because of an error.
- **`editId`** is random, chosen by the client. An edit sent again with the same ID is made only once, and gets the same `version`, with whatever has been merged since. The runner remembers an ID for as long as it has the version it made.
- **An edit with no changes** is valid, makes no new version, and brings the client up to date.
- **An edit too large for one message** is sent as several, one after another.

**Everyone else following the document gets `document/changed`:**

```json
{"method": "document/changed", "params": {
  "documentId": "doc_4", "from": 1, "version": 2,
  "changes": [{"start": 3, "end": 3, "text": "!"}],
  "by": {"kind": "device", "name": "Laptop"}, "state": {"…": "…"}
}}
```

- **`by.kind`** is `device`, `file` for a change on disk, or `command` for one made to many files at once (§11).
- **When only the state changed,** such as after a save, `from` and `version` are the same, and `changes` is empty.
- **When the changes don't fit in a message,** here or in any answer, `changes` is `null`, and the client reads the whole of `version` with `document/read`. The runner keeps that version until it's read. If someone types meanwhile, the client drops what it read, as it would any change it ignores.

### When changes cross

An edit made to an older version isn't refused. The runner merges it, by the rules below, and the answer has `merged`, which takes the client from its own text to the merged one.

**The client's rule:**

- It makes the changes in a `document/changed` or a `merged` only when nothing it has typed is unsent or unanswered, and its text is at the version they start from.
- Otherwise it ignores them, since the answer to its next edit brings everything it's missing.
- **When it has ignored changes and has nothing left to send, it sends an edit with no changes.** Otherwise it would stay behind for good, such as after someone types a letter and deletes it before it's sent.

So a client never has to merge anything, and text never moves under someone in the middle of typing.

**An edit crosses a change on disk, in different lines.** The document is at version 1. Another program changes `three` to `four`, just as someone types `!` after `one`:

| | Message | Text |
| --- | --- | --- |
| Runner sends | `document/changed`, `from` 1, `version` 2, by `file` | 2: `one`, `two`, `four` |
| Client sends, before that arrives | `document/edit` to `version` 1, adding `!` at 3 | |
| Client | Ignores the change, since its edit is unanswered | `one!`, `two`, `three` |
| Runner answers | `version` 3, and `merged` with `version` 4 and `[{"start": 9, "end": 14, "text": "four"}]` | 3: `one!`, `two`, `three`<br>4: `one!`, `two`, `four` |
| Client | Has typed nothing since, so makes the merged changes | `one!`, `two`, `four` |

If the client had typed more, it would have sent that as an edit to version 3. Another device following along gets `from` 1 to 2, then `from` 2 to 4, and never hears of 3.

**The same, in the same line.** The person types `!` after `three` instead:

| | Message | Text |
| --- | --- | --- |
| Runner sends | `document/changed`, `from` 1, `version` 2, by `file` | 2: `one`, `two`, `four` |
| Client sends, before that arrives | `document/edit` to `version` 1, adding `!` at 13 | |
| Runner answers | `version` 3, with nothing merged, and a conflict in `state` | 3: `one`, `two`, `three!` |

```json
"conflicts": [{"conflictId": "x_1", "start": 8, "end": 15, "other": "four\n", "from": {"kind": "file"}}]
```

### Merging

Merging is by line, and only the runner does it. It has three texts: the one the edit was made to, that text with the edit made, and the document as it is now.

- **Lines only one side changed** take that side's change. Changes to neighboring lines aren't a conflict.
- **Lines both sides changed the same way** are changed once.
- **Lines both sides changed differently are a conflict,** and so are different lines added at the same place.
- **A block replaced by the same number of lines** counts as that many separate changes, so reindenting a whole function conflicts only with the lines someone else edited in it.

**In a conflict, the text of whoever is typing stays in the document, and the other text is kept beside it.** That's the unsaved edits when the file changed on disk, and the arriving edit when a device's edit was made to an older version.

### Conflicts

- **A conflict** has the whole lines it covers in the document, as `start` and `end`, the `other` text for them, and where that came `from`. That's a `file` only when `other` is exactly what the file has there. Otherwise it's a `device`, with its `name`, even if part of it came from the file.
- **`other` is sent once** each time a connection opens the document, the first time that conflict is sent. When it's over 1 MiB, or the message wouldn't fit, it's `null`, and the client reads it straight away, using `document/read` with a `conflictId`. A client keeps it even when it ignores the change it came with.
- **Every `state` has every conflict's position,** worked out by the runner, for the `version` that came with it. Until the client's text is at that version, it can only estimate where they are, and can't settle one.
- **They're kept with the unsaved edits,** on disk, until someone settles them.
- **When the file changes again** in the lines of a conflict from the file, a new conflict takes its place. It covers every line of the ones it replaces, and `other` is all of the file's text for them now. One from a device stays as it was.
- **A conflict goes away by itself** when its `other` and the document come to say the same.
- **`document/resolve`** takes `documentId`, `version`, `conflictIds`, and `changes`. It makes the changes and removes the conflicts as one step. It answers with the same `version`, and `merged` to the new text, and the client changes nothing until then. If any of the conflicts is gone, nothing changes, and it gets `outOfDate`, since the other text may be different now. Keep Mine sends no changes. Use the File's puts each `other` in place of its lines. Compare sends whatever was chosen.

**Only the current version can be settled, saved, reverted, or given another encoding,** since a person chose it looking at that text. Any other gets `outOfDate`. The client sends its edits and waits for their answer first.

### A change on disk

- **With nothing unsaved,** the document takes the file's new text, sent as only the lines that changed.
- **With unsaved edits,** the two are merged, against the file's last text that the runner read.
- **The runner waits for a file being written in place to settle,** since many programs empty a file before writing it.
- **When the file is deleted,** `state.file` becomes `missing`. The document stays, and saving it makes the file again. That alone doesn't make it `unsaved`, or saving everything would bring back files deleted on purpose.
- **When the file is renamed** and the runner can tell, `state.path` changes and nothing else does. If that puts it over a file that has a document of its own, that document stays, and takes the new text as a change on disk. The renamed one becomes `missing`.

### Coming back after being disconnected

For each document it has open or has unanswered edits in, the client keeps the last text it shared with the runner, with its `documentId`, `version`, and `state`. With unanswered edits, it keeps this on its own disk, beside them. It opens the document again, giving what it has:

```json
{"id": 3, "method": "document/open", "params": {
  "path": "/home/sam/shop/notes.txt",
  "have": {"documentId": "doc_4", "version": 5, "hash": "n4bQ…"}
}}
```

`hash` is the SHA-256 of that shared text, as UTF-8. A client doesn't have to keep a large text on its own disk while it's connected, since the runner has it before it answers an edit. If it's then started again, it gives the text's `size` in place of a `hash`, and the runner has the shared text only under that `version`. When it doesn't, the edits have nothing to be made to, and the client keeps them on its disk. **A `documentId` the runner knows wins over the `path`,** so edits follow a file that was renamed meanwhile, and never land in another that took its name.

**1. The runner still has the shared text,** under that version, or as the document's or the file's text now. In place of `text`, the answer has `from`, the version it's under, and `changes`, from there to `version`.

- With nothing unanswered, the client makes the `changes`.
- With unanswered edits, it sends the one that was waiting, with the same `editId` and `changes`, made to `from`. What was typed after it goes in the next edit, made to the version in that answer.

**2. The runner doesn't have it.** The answer has the whole `text`, as for a first opening. With unanswered edits, the client sends its shared text back with `document/upload`, then its edits, as in 1, made to the uploaded version. With none, it takes the `text`.

**3. The runner lost its data.** The `documentId` is a new one. When the client's last `state` was `unsaved` or had conflicts, those may exist nowhere else. So whatever else the answer has, the client uploads its shared text with `keep`, then sends any edits. Otherwise it goes by 1 or 2.

**4. The runner has neither the file nor any text for it.** The answer's `text` is `null`, and its `state.file` is `missing`. The client uploads its shared text with `keep`, then sends any edits, so a deleted file's tab keeps its text.

**`document/upload`** takes `documentId`, and `text` in pieces of at most 1 MiB. Each after the first has the `uploadId` the first was answered with. The last has `"done": true`, and is answered like an edit.

- **Without `keep`,** the text only gives the edits that follow something to be merged against.
- **With `keep`,** the last piece also has `unsaved` and the `conflicts` from the client's last `state`. The text goes into the document, and every line that differs from what was there is a conflict. In 4 there was nothing there, so there are none. A conflict whose position doesn't fit the text is moved to the nearest line, and never refused.
- **A text can be as large as a file can be** (above), and gets `tooLarge` past that.
- **Until the last piece is answered,** the client keeps its old `documentId`, `version`, and `state`, and goes by those if it has to open the document again.

**An edit to a version the runner no longer has** gets `versionGone`, and the client opens the document again in the same way.

### Scratch files

A scratch file is a document that's in no file, until it's saved as one.

- **`documents/makeScratch`** makes an empty one, and answers with its `path`. The client opens that as any other. Nothing is ever at the path, which is in the runner's own folder. Its last part is the scratch file's name.
- **Its `state.file` is `scratch`,** and it's always `unsaved`. It's kept as unsaved edits are, so it survives restarts and crashes, and every device can open it.
- **Every scratch file is in the list of unsaved files in no project** (§10), with `"scratch": true`. It's never in a project's list, or in a search.
- **Saving it** is refused with `isScratch`. `document/saveAs` makes it an ordinary file, and its `state.file` is then `present`. Nothing can be saved as the path of a scratch file.
- **An empty one goes away** once `document/close` leaves nobody with it open. One that's open when its connection is lost stays.
- **`documents/deleteScratch`,** with `documentId` and `version`, throws one away for good. Only a person asks for it. It's refused with `isOpen` while anyone has it open, this connection included, and with `outOfDate` when that isn't its version any more.

### Encoding

`document/setEncoding`, with `documentId`, `version`, and `encoding`, saves the file in that encoding from then on, and counts as an unsaved edit. With `"reread": true`, it instead reads the file again as that encoding, and is refused with `hasUnsavedEdits` when there are any. It answers like an edit.

## 10. Saving

**`documents/save`** takes `documents`, each with a `documentId` and the `version` to save. It answers with `documents` in the same order, each with its `state`, or an `error`. One failing doesn't stop the others.

- **The runner reads the file again just before writing.** When it isn't as the runner last read it, the runner writes nothing, and treats it as a change on disk (§9). It sends that `document/changed` first, then answers `outOfDate`. The client can save again by itself, up to 3 times, if that brought no conflict. For a file it doesn't have open, it asks `documents/listUnsaved` for the new version first.
- **With `"ifPresent": true`** beside the `version`, a file that's gone isn't made again, and that document gets `outOfDate`. It's for a save that no person asked for, since another program may have deleted the file a moment before. The client doesn't save it again by itself while `state.file` is `missing`.
- **A document with a conflict** can't be saved until it's settled, and gets `hasConflicts`.
- **Text the file's encoding can't hold** gets `cannotEncode`, with the `offset` of the first such code point.
- **A save is answered once it's flushed to disk.** One that fails leaves the file and the unsaved edits as they were.

**`document/saveAs`** takes a `documentId`, the `version` to save, and a `path`. It writes the text there, in the document's encoding, making any folders missing above it. The document is then the new file's, as if it had been renamed: it keeps its `documentId` and `version`, and everyone who has it open, this connection included, gets `document/changed` with the new `state.path`. The file it had stays as it was last saved, and gets a document of its own when it's next opened.

- **It replaces a file only when given its `revision`** (§8) as `replace`, which is for a person to choose. Otherwise it's refused with `alreadyExists`, and with `outOfDate` when the file has changed since. A file that's open somewhere, or has unsaved edits, is never replaced, and gets `isOpen`. The document's own path always gets `alreadyExists`.
- **When it's refused,** nothing has changed. `hasConflicts` and `cannotEncode` mean the same as for a save.

**`document/revert`,** with `documentId` and `version`, throws away the unsaved edits and conflicts. It answers like an edit: the same `version`, and `merged` to the file's text. Only a person asks for it.

**Files with unsaved edits,** or with a conflict, open or not, are `{"path", "documentId", "version", "conflicts", "changedAt"}`, with `conflicts` as a count.

- **`documents/listUnsaved`,** with `projectId`, answers with `documents`. A client that wants to save them all asks for this first, since versions aren't sent as they change.
- **`documents/unsaved`** sends a project's connections the whole list, with its `projectId`, when a file joins it, leaves it, or gets or loses a conflict.
- **Files in no project** have a list of their own, with `projectId` as `null`, which goes to every signed-in connection. Scratch files are in it too (§9).

**Nothing else writes to a project's files,** apart from §8's file operations, `document/saveAs`, and `documents/changeTogether` and `documents/undoTogether` with `save`.

## 11. Changing many files at once

`documents/changeTogether` changes every file it's given, or none, even if the runner is killed partway. Rename and Replace in Files use it, after showing a preview.

- **`groupId`** is random, chosen by the client. Sent again with the same one, it's made only once, and gets the same answer.
- **`files`** is a list, each with a `path`, its `changes`, and what they were made to: a `documentId` and `version` for a file with a document, or the `revision` a search gave for one without.
- **`save`** is true to save each file too, as Replace in Files does. Otherwise they're left unsaved, as Rename does.
- **Nothing is merged here.** When any file isn't as given, or has a conflict, nothing changes, and the answer is `outOfDate`, with those files in `data.paths`.
- **A change that doesn't fit in one message** can't be split, so the app refuses it and says to narrow it.
- **It answers with `files`,** each with its `path`, `documentId`, `version`, `state`, and an `error` when it was changed but couldn't be saved. Every connection following one of them gets `document/changed`, this one included.
- **`documents/undoTogether`,** with `groupId`, puts every file back as one step, saving them again if they were saved, and answers the same way. It's refused with `outOfDate` if any has changed since. Sent again, it's done only once, and gets the same answer. The runner keeps the last 20 groups.

## 12. Search

**`search/files`,** with `projectId`, `query`, `limit`, and `includeIgnored`, answers with `files`, the best match first, each with its `path` and `matched`, the ranges of its path to highlight. An empty `query` gives the files opened most recently, from any device.

- **The letters of `query`** have to be in the path in the same order, in either case. Letters all together, at the start of a word, or in the file's own name count for more, and so does a file opened recently. Words with spaces between them can match in any order.
- **`limit`** is at most 1,000 here, and 10,000 for `search/text`. A higher one counts as that.
- **What Git ignores** is left out unless `includeIgnored` is true, except from the files opened recently. Git's own folders are always left out.
- **A project that's open** is answered fastest, since the runner keeps its files' names. With `includeIgnored`, a file made in an ignored folder can be missing from the first answers.

**`search/text`** takes:

- `projectId` and `query`
- `matchCase`, `wholeWords`, and `regex`
- `include` and `exclude`, lists of patterns as `.gitignore` writes them, and `includeIgnored`
- `limit`, the most matches to find
- `replacement`, when replacing

A regular expression has [RE2's syntax](https://github.com/google/re2/wiki/Syntax), and its `^` and `$` match at each line. In its `replacement`, `$1` or `${1}` is a group, `$0` the whole match, `${name}` a named group, `\n` a new line, `\r` a return, `\t` a tab, and `\$` and `\\` a plain `$` and `\`. `\U` and `\L` make what follows upper or lower case, up to a `\E`, and `\u` and `\l` do that to one letter. Anything else stays as it's written.

With several patterns in `include` or `exclude`, the last one that matches wins, and one that starts with `!` turns an earlier one around. Without any to `include`, every file is.

**Results come as they're found,** in `search/found`, before the answer:

```json
{"method": "search/found", "params": {"id": 12, "files": [{
  "path": "/home/sam/shop/src/Cart.php", "revision": "r_90",
  "matches": [{"start": 210, "end": 215, "line": 11, "lineStart": 200, "text": "    $this->total = 0;", "replacement": "sum"}]
}]}}
```

- **`id`** is the search request's own.
- **Unsaved edits are searched** in place of the file on disk. Such a file has a `documentId` and `version` in place of a `revision`, so either can go straight into `documents/changeTogether`.
- **`text`** is the line the match starts on, and `lineStart` is where it starts in the file. Of a long line, it's at most 500 bytes around the match, and `lineStart` is where that part starts.
- **`line`** counts from 0.
- **A `revision` from a search** stands for the file's text as well as its bytes, so it's no longer right once the file is read in another encoding.
- **A file with very many matches** can come in several parts, one after another.
- **`\r\n` counts as one line ending.** A regular expression never matches half of it, and a new line in the `replacement` becomes what the file has. A `query` with a `\r` of its own is compared as it is.
- **A match is never empty,** so `^` finds nothing by itself.
- **`replacement`** is what this match would become, with any groups filled in.
- **What isn't searched:** files that aren't text, links, and files over 256 MiB, since searching reads all of one at once.
- **The answer** comes when the search ends, with the counts of `files` and `matches`, and `limited`, true when there was more to find. It stops at the limit, or at 2 MiB of replacements. A bad regular expression gets `badPattern`.

Nothing more arrives about a search once it's answered, cancelled ones included.

## 13. The last commit's text

`git/committed`, with `path`, answers with a `state`, and with the `text` when the state is `committed`:

| `state` | Meaning |
| --- | --- |
| `committed` | The file is in the last commit |
| `new` | It isn't, and it's not ignored. Before the first commit, that's every file that isn't ignored |
| `ignored` | Git ignores it |
| `noRepository` | It isn't in a repository |
| `filtered` | What's committed isn't the file's own text, as with Git LFS |
| `tooLarge` | It's over 2 MiB, so it gets no marks |
| `unavailable` | The repository can't be read, such as a partial clone that doesn't have the file's text |

- **The runner never runs anything a repository names** to answer this. It decodes the text as it does the file's, and does Git's own line ending conversion itself.
- **`git/changed`,** with `projectId`, comes when the last commit may be a different one, such as after a commit or a change of branch. The client asks again for the files it's showing. It comes only for repositories the client has asked for a file from, in a project it has open. After reconnecting, the client asks again too.

## 14. Questions for a person

When the runner needs an answer, such as whether to trust a project, it asks every interactive connection that's signed in, and the ones that sign in later:

```json
{"method": "question/asked", "params": {
  "questionId": "q_3", "kind": "trust", "projectId": "p_2",
  "title": "Trust this project?", "text": "…", "about": {},
  "options": [{"optionId": "trust", "label": "Trust"}, {"optionId": "no", "label": "Don't Trust"}]
}}
```

- **`kind` and `about`** let an app show its own interface for a question it knows. For one it doesn't, it shows the `title`, `text`, and `options`. All of it is shown as plain text.
- **`question/answer`,** with `questionId`, `optionId`, and `"byPerson": true`, answers it. The first answer counts, and a later one gets `alreadyAnswered`.
- **`question/closed`,** with `questionId`, tells everyone it was asked that it's settled, or that the runner no longer needs an answer. It can come before the result of the client's own `question/answer`. An answer to a question the runner no longer needs gets `notFound`.
- **With nobody connected, it waits.** It's never answered by a timer or a default. A question doesn't outlast the runner: after a restart, what needed the answer asks again, with a new `questionId`.

Version 1 has no kinds of its own. D1 adds the first two.

**What needs a person:** `question/answer`, `runner/setListeners`, and `pairing/open`. The client sends `"byPerson": true` only when someone chose it in the app, or typed it at a terminal. The runner refuses these with `needsPerson` without it, and always refuses them from a connection that said it isn't interactive.

**What this doesn't stop:** a program running as you can open the Unix socket and claim to be a person. Only `pairing/open` has proof (§5). That includes answering whether to trust a project. `SECURITY.md` says so.

## 15. Opening from the command line

`transom path/to/file.php:42` sends **`open/request`** over the Unix socket, with a whole `path`, and a `line` and `column` if given, both from 1, as people write them.

1. The runner sends **`open/requested`,** with a `requestId` and the same details, to each interactive app connected over the Unix socket.
2. An app takes it with **`open/take`,** with `requestId`, and shows the file. The first one gets it, and the others get `alreadyAnswered`.
3. The command gets its answer, `{}`.

**Waiting until it's closed,** as `transom --wait` does, for a program that goes on with the file afterward, such as Git:

- **`"untilClosed": true`** in `open/request` asks for that, and `open/requested` passes it on. The command's answer then has the `requestId`.
- **The app sends `open/close`,** with `requestId`, once nothing in it shows the file any more. When the file has unsaved edits, the app asks the person first whether to save them.
- **The command hears `open/closed`,** with `requestId`. It also has `"lost": true` when the app's connection ended first, and then nobody has said that they're done with the file.
- **A request the command no longer waits for,** or that another app took, gets `notFound` from `open/close`.

**With no app connected,** the command gets `noApp`. It then starts the app and asks again with `"waitForApp": true`, and the runner holds the request until an app connects. Either way, it gets `noApp` when no app has taken it in 30 seconds. A folder opens as a project.

## 16. Errors

An error has a `code`, a `message`, and sometimes `data`. Clients act on the `code`, and treat one they don't know as a general failure. A `message` is one plain sentence that never holds a path, a name, or any file's text, so it can be logged. None of an error ever holds a key, a password, or a pairing code.

| Code | Name | When |
| --- | --- | --- |
| -32600 | `invalidRequest` | It isn't a valid request |
| -32601 | `methodNotFound` | The runner doesn't know the method |
| -32602 | `invalidParams` | The parameters are missing or wrong, such as an offset inside a code point |
| -32603 | `internalError` | The runner failed |
| 1000 | `unauthenticated` | The connection hasn't signed in |
| 1001 | `signInFailed` | Signing in failed, for any reason |
| 1002 | `rateLimited` | Too many failures. `data.retryAfter` is in seconds |
| 1003 | `pairingRefused` | No window is open, or the token is wrong, used, or expired |
| 1004 | `presenceFailed` | Nobody proved they were there |
| 1005 | `needsPerson` | A person has to choose this |
| 1006 | `localOnly` | It works only on the Unix socket |
| 1007 | `notListening` | The runner has no address for a device to reach |
| 1010 | `cancelled` | The client cancelled it |
| 1011 | `notFound` | `data.kind` says what: `path`, `project`, `document`, `device`, `question`, `group`, `upload`, `request`, or `pairingPassword` |
| 1012 | `alreadyAnswered` | Another client got there first |
| 1013 | `noApp` | No app is connected on this computer |
| 1020 | `unreadable` | The file or folder can't be used. `data.reason` is `denied`, `needsAccess`, `wrongKind`, `tooLarge`, or `overLargest` |
| 1021 | `notText` | The file isn't text the runner can write back exactly |
| 1022 | `alreadyExists` | Something is already at that path |
| 1023 | `noTrash` | There's no trash, so deleting would be permanent |
| 1024 | `writeFailed` | `data.reason` is `denied`, `readOnly`, `full`, or `other` |
| 1025 | `isOpen` | The file to replace is open, or has unsaved edits, or the scratch file to delete is open |
| 1026 | `isScratch` | A scratch file is in no file to save it to |
| 1030 | `outOfDate` | It changed since the version or revision given |
| 1031 | `versionGone` | The runner no longer has that version |
| 1032 | `hasConflicts` | A conflict has to be settled first |
| 1033 | `hasUnsavedEdits` | There are unsaved edits this would lose |
| 1034 | `cannotEncode` | The file's encoding can't hold the text. `data.offset` says where |
| 1040 | `badPattern` | The regular expression isn't valid |

**`needsAccess`** means macOS is keeping the runner out of a folder, or is waiting for an answer on the Mac's own screen. `data.folder` is the folder, and `data.setting` is where in System Settings to allow it.

## 17. Fixtures

**Exchanges,** in `fixtures/exchanges/`, each show one conversation:

```json
{
  "description": "What it shows.",
  "connections": {"mac": {"transport": "local", "client": {"kind": "app", "version": "1.0", "platform": "macOS"}, "interactive": true}},
  "steps": [
    {"on": "mac", "client": {"id": 1, "method": "hello", "params": {}}},
    {"on": "mac", "runner": {"id": 1, "result": {}}},
    {"on": "mac", "types": {"documentId": "doc_4", "changes": []}},
    {"on": "mac", "shows": {"documentId": "doc_4", "text": "one!\n", "unsaved": true, "conflicts": []}}
  ]
}
```

A `tls` connection also has the `keyHash` it pinned, and its `deviceId` unless it's about to pair.

| Step | What it is |
| --- | --- |
| `client`, `runner` | A message, in the order they happen. With `"malformed": true`, it's one no proper client sends, and only the Go tests play that exchange |
| `types`, `saves`, `resolves`, `reverts`, `scrolls` | Something a person does, which the client turns into messages |
| `drops`, `connects` | The connection is lost, and made again |
| `relaunches` | The app is killed and started again, with only what it had put on disk |
| `disk` | Another program writes `text` to a `path`, renames it with `renamedTo`, or deletes it with `deleted`. Clients skip it |
| `losesData` | The runner starts again with nothing it had stored. Clients skip it |
| `shows` | The exact text that device must then have, up to the first part that hasn't arrived, whether it's `unsaved`, and each conflict's other text. Or the `agreement` it came to about versions |

- **`{"$": "edit1"}`** stands for a value the client makes up, such as an `editId` or a signature. The first use sets it, and later ones must match. Request IDs are matched the same way. The runner's values are written plainly, and a test that plays an exchange against a real runner matches them by their fields, such as `documentId`.
- **What's typed is held** until the next `client` step, so a fixture decides what goes in each edit.
- **A client makes these requests by itself,** and the test only checks them: `hello`, `auth/signIn`, reopening after a drop or a relaunch, the parts of a large document, edits, uploads, and saving again after a refusal. For any other `client` step, the test asks the client to make that request.
- **A client's tests** play the runner's side, do the person's steps, and check that the client sends the fixture's messages and shows its text, byte for byte. `changes` a client sends are compared by the text they make, since two ways of writing the same edit are both right.
- **The Go tests also check every exchange against this file:** each message's fields, with none unknown, that every request gets one answer unless its connection drops, who may send what before signing in, that every version's text agrees with the changes that lead to it, and that every message in §18 and every error in §16 is in some fixture.

**These have to be there:** both worked examples in §9, a letter typed and deleted as a change arrives, a waiting edit sent again with more typed after it, a relaunch with an unanswered edit, a file renamed while a device was away, and a runner that lost its data while a device had unsaved edits.

**Tables,** beside them, are lists of cases for one rule each: `versions.json`, `framing.json`, `signing.json`, with a made-up key, the bytes a device signs, and signatures for the runner to accept and refuse, `pairing-code.json`, `changes.json` for making changes to a text, and `merging.json`, which only the runner uses, from B3 on.

Names, keys, and paths in fixtures are made up.

## 18. Messages

**L** works only on the Unix socket, **B** works before signing in, and **P** needs a person.

| Requests | |
| --- | --- |
| `hello`, `health`, `auth/signIn`, `pairing/pair` | B |
| `ping` | |
| `runner/status` | |
| `runner/setListeners` | P |
| `pairing/open` | L, P |
| `pairing/close`, `pairing/setPassword` | L |
| `devices/list`, `devices/revoke` | |
| `projects/list`, `projects/add`, `projects/remove`, `projects/open`, `projects/close` | |
| `folders/list`, `folders/unfollow` | |
| `files/create`, `files/move`, `files/duplicate`, `files/delete`, `files/read` | |
| `files/look`, `files/send`, `files/put`, `files/undoAdding` | |
| `document/open`, `document/read`, `document/close`, `document/upload` | |
| `document/edit`, `document/resolve`, `document/revert`, `document/setEncoding` | |
| `document/saveAs`, `documents/save`, `documents/listUnsaved`, `documents/changeTogether`, `documents/undoTogether` | |
| `documents/makeScratch`, `documents/deleteScratch` | |
| `search/files`, `search/text` | |
| `git/committed` | |
| `editorConfig/read` | |
| `question/answer` | P |
| `open/request`, `open/take`, `open/close` | L |

| Notifications | From |
| --- | --- |
| `cancel` | Client |
| `connection/closing` | Runner |
| `pairing/completed` | Runner |
| `projects/changed` | Runner |
| `folders/changed` | Runner |
| `document/changed` | Runner |
| `documents/unsaved` | Runner |
| `search/found` | Runner |
| `git/changed`, `git/marked` | Runner |
| `editorConfig/changed` | Runner |
| `question/asked`, `question/closed` | Runner |
| `open/requested`, `open/closed` | Runner |

## 19. Named, and not written yet

The slices that build these write their part of this file, with its fixtures:

| Part | Names start with | Slice |
| --- | --- | --- |
| Trust, and installing tools | `trust/`, `tools/` | D1 |
| Where tools run, and their settings | `settings/` | D2 |
| Language features | `language/` | D3, D4 |
| Diagnostics, linters, and fixers | `problems/`, `fixers/` | D5 |
| Debugging | `debug/` | E1 |

- **Language features keep the Language Server Protocol's shapes,** and debugging keeps the Debug Adapter Protocol's, so the runner passes on as much as it can unchanged. A message names a document's text by its `documentId`, and a `version` or the `editId` that makes it, so a completion doesn't wait for an edit's answer, and an answer about older text can be dropped.
- **Their positions are a `line` and a `character`,** both from 0, with `character` counting bytes of UTF-8, which the Language Server Protocol allows. The runner converts for a server that counts otherwise.
- **Adding one** is a new entry in `features`, not a new version.
