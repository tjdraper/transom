# E1. The debugger, with Xdebug in Docker

**Phase E: Debugging** · Mixed, 3–4 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The Debug Adapter Protocol** in the runner, and the PHP adapter.
- **Listening on 9003** only while debugging is on, and only for this computer and its containers (§11). On Linux, that means Docker's own network address, never every address. That isn't enough by itself, since Linux can accept a connection for one of its addresses from any network, so check where each connection comes from too. Test that another computer is refused.
- **A firewall can block containers silently,** and Omarchy's does by default. When debugging is on and nothing connects, say so, and show the exact rule to add. Transom never changes the firewall itself.
- **On Linux,** containers may also need a Compose setting to reach the computer. Check for it, and show it.
- **The port is taken,** such as by PHPStorm: say what has it.
- **Path mapping** from D2. When a path can't be matched, ask once and remember.
- **Breakpoints:** in the gutter, with conditions and hit counts, logging without stopping, and on exceptions. They move with the code as it's edited, and stay after quitting.
- **When stopped:** the stack, variables, watches, evaluating an expression, values beside the code, and PHPStorm's stepping shortcuts.
- **The debug panel** shows only while debugging, and stays out of the way otherwise.
- **Several requests at once,** since one page can make many.

**Done when:** a breakpoint in a PHP project running in Docker stops a request made in the browser, once with the runner on a Mac and once on Omarchy, with the app on another computer.
