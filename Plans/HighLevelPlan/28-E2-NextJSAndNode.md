# E2. Next.js and Node in Docker

**Phase E: Debugging** · Mixed, 1–2 sessions

References like §3 point to [00-Info.md](00-Info.md).

- **The JavaScript adapter,** attaching to the ports the container publishes for Node's 9229 and 9230, whatever numbers it gives them.
- **Next.js runs more than one process.** Find which one runs server components, route handlers, and middleware, and attach to each that matters without asking.
- **Source maps** from both of Next.js's bundlers.
- **Code that runs in the browser** comes later, in I1. Keep the panel and breakpoints ready for both at once.
- **Reattaching** when the dev server restarts.
- **Warn about an open debug port.** Anyone who can reach Node's debugger can run code. When a container publishes it on every address, say so, and show the Compose line that keeps it to this computer.

**Done when:** a breakpoint in a server component of a Next.js project running in Docker stops on a page load, and still does after the dev server restarts.
