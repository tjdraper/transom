# A4. The Transom protocol

**Phase A: Foundations** · Engine, 2–3 sessions, needs you

References like §3 point to [00-Info.md](00-Info.md).

- **The spec,** in `Protocol/spec.md`. Settled here: framing, hello and versions, sign-in, pairing, devices, projects, folders and file operations, open documents, saving, watching, search, the last commit's text for the gutter, questions for a person, and opening a file from the command line.
- **Only named here:** diagnostics, language features, tools and their settings, fixers, and debugging. The slices in D and E write those parts of the spec, with their own fixtures, when they build them.
- **Open documents** are the new part. An edit is sent as a change against a numbered version, and the runner answers with the version it reached. Two cases need care, and fixtures:
  - An edit crosses a change on disk.
  - A device comes back with edits it made while disconnected, and the file has other edits since (§5).
- **Large files** arrive in pieces, so the first screen shows before the rest.
- **Cancelling:** a completion or search that no longer matters is dropped at once.
- **Different versions** of the app and runner keep working together, or say which one to update.
- **Fixtures** in `Protocol/fixtures/`, and clients in Go, Swift, and C++ that pass them.
- **Language features keep the Language Server Protocol's shapes** where they fit, and debugging keeps the Debug Adapter Protocol's, so the runner translates as little as possible.

**Done when:** you've agreed to the spec, and all three clients pass every fixture, both crossing cases included.

---

## Progress

- [x] [The spec](../../Protocol/spec.md)
- [x] An independent review of it, with its findings fixed
- [x] You've agreed to it
- [x] The fixtures
- [x] The client in Go
- [x] The client in Swift
- [x] The client in C++

## Decisions

- **The runner does all the merging.** An edit made to an older version is merged and answered with what changed. A client shows changes from elsewhere only when nothing it has typed is unanswered, so no client needs merging code.
- **In a conflict, the text of whoever is typing stays in place,** and the other text is kept beside it until someone chooses. A file with a conflict can't be saved.
- **An edit is answered once it's flushed to disk in the runner's data folder,** not some time after typing stops. An answered edit then survives a power cut. B3 measures what flushing costs.
- **The app keeps unanswered edits on its own disk,** connected or not, since it can be killed at any moment.
- **If the runner loses its data,** a device's unsaved text comes back as conflicts for you to look over, and is never dropped.
- **A large file can't be edited until all of it has arrived.** Its first screen still shows at once. Files up to 256 KiB arrive whole.
- **An edit has an ID,** so sending it again after a dropped connection can't make it twice.
- **No session tokens.** A device signs each time it connects, which takes no longer.
- **No repeating pings.** The system's own TCP keepalive notices a device that vanished.
- **A pairing window opens only at the runner's computer,** never from a paired device.
- **One file is one document in a client,** even when it's opened by two paths. A file the runner refused is tried again when it's opened again.
- **The fixtures caught Go's test cache out:** it doesn't notice changes outside `Runner/`, so `Scripts/build-and-test.sh` always runs the runner's tests again.

## For the slices that build on this

- **The clients have no network code.** Each is a session that says what to send next and takes what arrives, so a fixture can drive it step by step. B1 and B4 connect it to the Unix socket and TLS.
- **The runner's side of merging is B3's,** with `merging.json`. B3 can also play every exchange against the real runner.
- **The apps have to write the kept edits to disk** each time a document changes, without making typing wait (C1). The client gives what to keep, and takes it back at launch.
- **The Swift and C++ clients have types only for connecting, pairing, documents, and saving.** Each later slice adds the ones it uses. Go has them all.
- **The Go and Swift clients hold a document's text as one string,** which copies the whole file for each key. The C++ one uses the core's text tree. The Mac's has to as well before C4, to meet §6 in large files.
