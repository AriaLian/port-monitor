<img src="docs/icon.png" width="96" alt="">

# Port Monitor

A tiny macOS menu bar app that shows which dev servers are listening on your ports, what they cost, and lets you stop them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img src="docs/screenshot.png" width="460" alt="Port Monitor's panel: dev servers, services, databases and a headless Chrome with their logos, CPU, memory and age, filter tags and a search box">
</picture>

If you start `vite`, `next dev`, `python -m http.server` or a local API in many repos and worktrees, some of them keep running for days after you forget them. Port Monitor puts a count in the menu bar and turns it orange when one has been up for more than 2 days or is using a lot of CPU.

- **Native and small.** SwiftUI `MenuBarExtra`, no dependencies, about 1,100 lines. Everything runs locally; it makes no network requests.
- **One row per listening port**, with the logo of what it runs (Next.js, Vite, Node, Python, Go, Postgres, Redis and more) and filter tags for dev servers, services, databases, browsers and everything else: process, CPU, memory and age, plus the working directory shortened to `repo / worktree`. Click a row for the full command, folder, start time and processes; click the command to copy it or the folder to open it.
- **Search** by port, process, project or PID (<kbd>⌘K</kbd>).
- **The whole cost.** CPU and memory include child processes (`+1` for vite's esbuild, `+11` for a headless Chrome's renderers). Memory is the footprint Activity Monitor shows, so shared pages are not counted twice.
- **Is anyone using it?** Each row shows its open connections, and its details list each one: the app and pid on this Mac, or the address of another device on your network. A browser tab keeps a vite HMR socket open, so 0 connections on a vite server usually means no tab is open.
- **Stop, or stop for later.** Stop sends SIGTERM to the server and its children after one confirm. Later does the same but remembers the exact command, folder and PATH, so Start brings it back.
- **Only your dev servers get a Stop button.** System services, apps in `/Applications`, editor helpers and other users' processes sit in a collapsed "Other listeners" section. Headless Chrome started by a script counts as a dev server.
- Sort by port, CPU, memory or age; click the column again to reverse.

## Install

Needs macOS 14 or later and the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
git clone https://github.com/AriaLian/port-monitor.git
cd port-monitor
./build.sh --install   # builds PortMonitor.app, copies it to ~/Applications and launches it
```

`./build.sh` alone builds `build/PortMonitor.app` without installing. The app signs itself ad hoc, so it runs on the Mac that built it.

It opens at login from then on. Uncheck "Open at login" in the panel to turn that off.

## Settings

```sh
defaults write local.port-monitor ageLimitHours -float 24     # warn after 24 h instead of 48
defaults write local.port-monitor cpuLimit -float 80          # warn at 80% CPU instead of 50%
defaults write local.port-monitor projectsDir "~/code"        # where your repos live (default ~/Projects)
```

The list refreshes every 3 s while the panel is open and every 30 s otherwise.

## Files

- Servers stopped with Later: `~/Library/Application Support/PortMonitor/stopped.json`
- Output of servers started again: `~/Library/Logs/PortMonitor/port-<port>.log`

## Command line

- `PortMonitor --dump` prints what it sees, as text, and exits.
- `PortMonitor --snapshot <dir>` draws the panel to PNGs without opening it (`--demo` uses sample data, as in the screenshot above).

The binary is `~/Applications/PortMonitor.app/Contents/MacOS/PortMonitor`.

## Limitations

- Only TCP listeners are shown. A browser driven over a pipe (Playwright's default) has no port, so it does not appear.
- Start runs the command again with its PATH but not the rest of its original environment (for example variables `npm run` sets).
- A server that ignores SIGTERM shows "Still listening"; there is no force quit yet.

## License

[MIT](LICENSE). The logos in `Resources/Icons` come from [Simple Icons](https://simpleicons.org) (CC0); the brands they show are trademarks of their owners.
