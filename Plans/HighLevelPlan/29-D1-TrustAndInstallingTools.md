# D1. Trust and installing tools

**Phase D: Languages** · Engine, 2–3 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Trust comes first.** Nothing a project names or carries runs until you've trusted it (§4). This slice builds the question, and everything later in D and E goes through it.
- **What trust covers:** the project and its sub-projects, on that runner. Settings a project shares in a file, such as which container to use (D2), are asked about again when they change. Trust can be taken back.
- **The runner's half of a language module** (§8): the language server, linters, fixers, and debugger. Each tool's entry gives its config file names, how to run it, how it takes text, what its exit codes mean, and its output format, from a few standard ones: SARIF, Checkstyle, JSON, and a regular expression for the rest.
- **Finding tools:** the project's own copy first, then the computer's, then one Transom downloaded. TypeScript's language server is the exception (§8).
- **Installing tools** after asking, into the runner's data folder. Each entry names one way, and the platforms it works on:
  - a release download, at a pinned version and checksum
  - an npm or Composer package, with a lockfile that pins everything it brings, and no install scripts
  - Go's own installer, at a pinned version
  - the system's packages, which Transom names but never installs
- **Node:** many language servers and both debug adapters need it. Transom downloads its own copy when there isn't a recent enough one.
- **A tool that can't run on a platform** says so in the status bar, such as clangd on an arm64 server without a system package.
- **The PATH** comes from your login shell, fish included, since a service doesn't start with it.

**Done when:** a tool from each way of installing is offered, installed, checked, and run on a fresh Linux server, a wrong checksum is refused, and nothing in an untrusted project full of traps runs.
