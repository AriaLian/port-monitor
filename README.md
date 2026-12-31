<p align="center">
  <img src="docs/icon.png" width="128" alt="Port Monitor icon">
</p>

<h1 align="center">Port Monitor</h1>

<p align="center">
  A native macOS menu bar app that lists every local port with the logo, CPU, memory and age of what serves it,
  and lets you stop a server or park it to start again later. SwiftUI, no dependencies, macOS 14+.
</p>

<p align="center">
  <a href="https://github.com/AriaLian/port-monitor/releases/latest"><img src="https://img.shields.io/github/v/release/AriaLian/port-monitor?label=release" alt="Latest release"></a>
  <a href="https://github.com/AriaLian/port-monitor/releases"><img src="https://img.shields.io/github/downloads/AriaLian/port-monitor/total?label=downloads" alt="Downloads"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/AriaLian/port-monitor?label=license" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white" alt="Swift 5.9">
  <a href="https://github.com/AriaLian/homebrew-tap"><img src="https://img.shields.io/badge/Homebrew-arialian%2Ftap-FBB040?logo=homebrew&logoColor=white" alt="Homebrew tap"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#settings">Settings</a> ·
  <a href="#files">Files</a> ·
  <a href="#command-line">Command line</a> ·
  <a href="#limitations">Limitations</a>
</p>

<p align="center">
  <img src="docs/screenshot.png" width="49%" alt="Port Monitor's panel in light mode: dev servers, services, databases and a headless Chrome with their logos, CPU, memory and age">
  <img src="docs/screenshot-dark.png" width="49%" alt="The same panel in dark mode">
</p>

<hr>

If you start `vite`, `next dev`, `python -m http.server` or a local API in many repos and worktrees, some of them keep running for days after you forget them. Port Monitor puts a count in the menu bar and turns it orange when one has been up for more than 2 days or is using a lot of CPU.

- **Native and small.** SwiftUI `MenuBarExtra`, no dependencies, about 1,100 lines. Everything runs locally; it makes no network requests.
- **One row per listening port**, with the logo of what it runs (Next.js, Vite, Node, Python, Go, Postgres, Redis and more) and filter tags for dev servers, services, databases, browsers and everything else: process, CPU, memory and age, plus the working directory shortened to `repo / worktree`. Click a row for the full command, folder, start time and processes; click the command to copy it or the folder to open it.
- **Search** by port, process, project or PID (<kbd>⌘K</kbd>).
- **The whole cost.** CPU and memory include child processes (`+1` for vite's esbuild, `+11` for a headless Chrome's renderers). Memory is the footprint Activity Monitor shows, so shared pages are not counted twice.
- **Is anyone using it?** Each row shows its open connections, and its details list each one: the app and pid on this Mac, or the address of another device on your network. A browser tab keeps a vite HMR socket open, so 0 connections on a vite server usually means no tab is open.
- **Who started it?** A dev server's details show what launched it: a Claude Code or Codex session, with its folder and pid (and, for Claude Code, the conversation's title from its transcript in `~/.claude/projects`), or else the parent process, or that the parent has exited. When an agent started it, Stop and Later warn that the agent may start it again.
- **Stop, or stop for later.** Stop sends SIGTERM to the server and its children after one confirm. Later does the same but remembers the exact command, folder and PATH, so Start brings it back.
- **Mute a noisy one.** A dev server whose processes play sound (a headless browser on a page with audio) gets a Mute button, and **Mute all** beside the search field mutes every one that plays, including ones that start later. It silences only that server's processes, through a Core Audio process tap, so macOS asks once for permission to record system audio; nothing is recorded or kept. Needs macOS 14.2 or later.
- **Only your dev servers get a Stop button.** System services, apps in `/Applications`, editor helpers and other users' processes sit in a collapsed "Other" section. Headless Chrome started by a script counts as a dev server.
- Sort by port, CPU, memory or age; click the column again to reverse.

## Install

Needs macOS 14 or later, on Apple silicon or Intel.

### Download

1. Download `PortMonitor-<version>.zip` from the [latest release](https://github.com/AriaLian/port-monitor/releases/latest) and unzip it.
2. Move `PortMonitor.app` to Applications and open it.
3. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the message about Port Monitor. Or run this once in Terminal:

   ```sh
   xattr -dr com.apple.quarantine /Applications/PortMonitor.app
   ```

### Homebrew

```sh
brew tap arialian/tap
brew trust arialian/tap   # Homebrew asks you to trust a tap that is not its own
brew install port-monitor
```

Homebrew builds it on your Mac, so macOS does not block it, and it needs Command Line Tools that match your macOS. Follow the note it prints at the end to link the app into `~/Applications`.

### Build from source

Needs the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
git clone https://github.com/AriaLian/port-monitor.git
cd port-monitor
./build.sh --install   # builds PortMonitor.app, copies it to ~/Applications and launches it
```

`./build.sh` alone builds `build/PortMonitor.app` without installing; `./build.sh --release` builds it for Apple silicon and Intel and zips it for a release. The app is signed ad hoc, not with a Developer ID.

Either way, it opens at login from then on. Uncheck "Open at login" in the panel to turn that off.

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
- Mute lasts while Port Monitor runs: quitting it brings the sound back.

## License

[MIT](LICENSE). The logos in `Resources/Icons` come from [Simple Icons](https://simpleicons.org) (CC0); the brands they show are trademarks of their owners.
