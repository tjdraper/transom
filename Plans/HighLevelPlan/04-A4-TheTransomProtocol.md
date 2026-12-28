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
