# The Transom protocol

What the app and the runner say to each other. The spec is [`spec.md`](spec.md).

`fixtures/` holds the JSON examples that every client's tests read: the runner in Go (`Runner/internal/protocol` and `Runner/internal/client`), TransomKit in Swift (`Apple/TransomKit`), and the Linux app in C++ (`Linux/src/Protocol`). The clients share these files and no code for the protocol. TransomKit and the Linux app both hold texts in the core's `Rope`, and its `ArrivingText` says which piece of one to ask for. A change to the protocol changes the spec, the fixtures, and every client together.

`fixtures/exchanges/` holds whole conversations, and the files beside it are tables of cases for one rule each. The spec's §17 says how to read them.
