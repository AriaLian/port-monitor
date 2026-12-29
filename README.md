# Port Monitor

A macOS 14+ menu bar app that lists local TCP listeners, so forgotten dev servers are easy to spot and stop.

- The menu bar shows the number of dev listeners and turns orange when one has run for more than 2 days or uses 50% CPU or more.
- One row per port: process, CPU, memory, age, and the working directory as `repo / worktree`; hover a row for the full command.
- CPU and memory are the listener plus its child processes (`+N`, e.g. esbuild); memory is the phys footprint Activity Monitor shows, so shared pages are not counted twice. Hover lists each process.
- Each row shows its established connections and, on hover, which local apps hold them (an open tab keeps a vite HMR socket; `http.server` and API backends are usually at 0 even in use).
- Chrome started with `--headless` or `--remote-debugging-port` (e.g. Puppeteer) is listed as a dev row, with its renderer and GPU processes summed.
- Stop sends SIGTERM to the listener and its child processes after a confirm, and shows the port as freed.
- Later does the same, but first records the listener's exact argv, cwd and PATH under "Stopped for later" (`~/Library/Application Support/PortMonitor/stopped.json`); Start runs it again, detached, with output in `~/Library/Logs/PortMonitor/port-<port>.log`. Only servers stopped with Later are kept.
- VS Code, Claude, apps under `/Applications`, system processes and other users' processes are listed under "Other listeners", without Stop.
- The list refreshes every 3 s while open and every 30 s otherwise.

## Build and install

Needs only the Command Line Tools (no Xcode).

```sh
./build.sh            # build/PortMonitor.app
./build.sh --install  # copy to ~/Applications and launch
```

Each launch from the bundle registers it as a login item unless "Open at login" was unchecked in the panel.

## Settings

```sh
defaults write local.port-monitor ageLimitHours -float 24   # default 48
defaults write local.port-monitor cpuLimit -float 80        # default 50
```

## Debug flags

- `PortMonitor --dump` prints the scan and the login item status as text, then exits.
- `PortMonitor --snapshot <dir>` renders the panel to PNGs (no Screen Recording permission needed).
