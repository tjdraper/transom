# I1. Debugging code in the browser

**Phase I: Additions** · Mixed, 2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **Breakpoints in code that runs in the browser,** such as React components, beside E2's for code that runs on the server, with one set of breakpoints and one debug panel for both.
- **Chrome and other Chromium browsers,** through the JavaScript adapter E2 uses. Firefox and Safari need other tools, so leave them out.
- **The browser is usually on the computer you're at, not the runner's.** The app starts the browser there and passes its debugging connection to the runner over the paired connection.
- **A separate browser profile,** never your everyday one, since anything that reaches a browser's debug port can read what it's signed in to. The port accepts connections only from the same computer, and closes with the debugging session.
- **Source maps** for code from the dev server, with paths matched as in E1.
- **Mac and Linux only.** On iPad and iPhone, the command is dimmed.

**Done when:** a breakpoint in a client component and one in a server component both stop during the same page load, from the Mac app and the Linux app, with the runner on another computer.
