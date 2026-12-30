# D2. Running tools in containers

**Phase D: Languages** · Engine, 2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The setting for each sub-project** (§8): on the runner's computer, which is the default, with a chosen PHP or Node, or in a named container.
- **Language servers always run on the runner's computer,** reading the project's files there. Linters, fixers, and debuggers follow the setting.
- **Packages installed for another system:** a `node_modules` made in a Linux container holds programs a Mac can't run. Notice this, and suggest running that sub-project's tools in its container.
- **Choosing a version** from what's installed, such as Homebrew's several PHPs.
- **In a container,** through `docker exec`, with Docker, OrbStack, and Podman.
- **Stopping a tool** has to stop it inside the container. Ending `docker exec` can leave it running, so track the process and end it there.
- **Path mapping,** filled in from the Compose file's volumes, and applied to arguments and results. E1 uses the same mapping.
- **A stopped container** is reported once, and checks start again when it does. Transom never starts containers itself.
- **Kept on the runner,** not in the project, unless you choose to share it in a file there.

**Done when:** PHPStan and PHPCS run for a real PHP project inside its container, their output comes back with this computer's paths, and a cancelled run leaves nothing running in the container.
