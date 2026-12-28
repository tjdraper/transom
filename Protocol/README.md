# The Transom protocol

What the app and the runner say to each other. Slice [A4](../Plans/HighLevelPlan/04-A4-TheTransomProtocol.md) writes the spec here, as `spec.md`.

`fixtures/` holds the JSON examples that every client's tests read: the runner in Go (`Runner/internal/protocol`), TransomKit in Swift (`Apple/TransomKit`), and the Linux app in C++ (`Linux/src/Protocol`). The clients share these files and no code. A change to the protocol changes the spec, the fixtures, and every client together.

So far there's one, `versions.json`, which says when an app and a runner can work together, and which to update when they can't.
