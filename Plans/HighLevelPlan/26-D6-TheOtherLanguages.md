# D6. The other languages

**Phase D: Languages** · Engine, 2–3 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Servers for the rest of §8:** Swift and Objective-C, Go, C and C++, QML, Python, CSS, HTML, JSON, YAML, Bash, Dockerfile, SQL, and Twig. Record the choice for each here, and which have none worth using.
- **JSON and YAML schemas,** so `composer.json`, `package.json`, Compose files, and GitHub workflows complete and check themselves. They ship with the runner, or are downloaded after asking.
- **Swift in Xcode projects** needs a bridge, such as `xcode-build-server` or a newer one. Choose one that keeps up as files are added, without building in Xcode by hand.
- **Twig:** try PHPantom first, since it says it handles Twig outside Symfony, then Symfony's own server.
- **What can wait:** QML, CMake, and SQL are highlighted from C2. If a server for one takes real work, leave it for §13.

**Done when:** definitions and callers work in an Xcode project, a Go module, a C++ project, and a Python script, and each language without a server says so in the status bar.
