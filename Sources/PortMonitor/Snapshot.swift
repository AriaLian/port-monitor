import AppKit
import SwiftUI

/// `--snapshot <dir>`: draws the panel's view on live data into PNGs and quits (MenuBarExtra can't be opened from code).
/// Add `--demo` to draw made-up listeners instead, for the README, and `--appearance light|dark` to fix the look.
@MainActor
enum Snapshot {
    static func fillDemo(_ store: Store) {
        let mb = 1024
        // CPU and memory are split 80/20 between the listener and its helpers.
        func row(_ port: Int, _ name: String, _ place: String, _ tech: Tech, cpu: Double, mem: Int, hours: Double, helpers: [String] = [],
                 peers: [Peer] = [], origin: Origin? = nil, dev: Bool = true, pid: Int32) -> Listener {
            let share = helpers.isEmpty ? 1.0 : 0.8
            let procs = [ProcessUsage(pid: pid, name: name, cpu: cpu * share, rssKB: Int(Double(mem * mb) * share))]
                + helpers.enumerated().map {
                    ProcessUsage(pid: pid + 1 + Int32($0.offset), name: $0.element, cpu: cpu * 0.2 / Double(helpers.count),
                                 rssKB: Int(Double(mem * mb) * 0.2) / helpers.count)
                }
            return Listener(pid: pid, port: port, address: "127.0.0.1", name: name, uid: getuid(), processes: procs,
                            elapsed: hours * 3600, command: name, executable: "", cwd: "~/Projects/" + place, place: place,
                            isDev: dev, peers: peers, tech: tech, origin: origin)
        }
        let safari = "/Applications/Safari.app/Contents/MacOS/Safari"
        let storefrontPeers = [
            Peer(host: "127.0.0.1", port: 61273, pid: 812, app: "Safari", executable: safari, isLocal: true),
            Peer(host: "127.0.0.1", port: 61290, pid: 812, app: "Safari", executable: safari, isLocal: true),
            Peer(host: "192.168.1.23", port: 52110, pid: nil, app: nil, executable: "", isLocal: false),
        ]
        store.listeners = [
            row(3000, "node next", "storefront", .next, cpu: 1.2, mem: 310, hours: 2.2, helpers: ["next-server"],
                peers: storefrontPeers,
                origin: Origin(agent: "Claude Code", pid: 3920, command: "claude", place: "storefront",
                               title: "Checkout page redesign", orphaned: false),
                pid: 4101),
            row(5173, "node vite", "storefront / feature-login", .vite, cpu: 0, mem: 96, hours: 76, helpers: ["esbuild"], pid: 4210),
            row(8000, "python -m http.server", "docs-site", .python, cpu: 0, mem: 12, hours: 314, pid: 4302),
            row(8080, "api-server", "inventory-api", .go, cpu: 64, mem: 140, hours: 1.1, pid: 4405),
            row(5432, "postgres", "homebrew", .postgres, cpu: 0.1, mem: 38, hours: 200, helpers: Array(repeating: "postgres", count: 6), pid: 4600),
            row(6379, "redis-server", "homebrew", .redis, cpu: 0.2, mem: 9, hours: 200, pid: 4700),
            row(9222, "Headless Chrome", "storefront", .chrome, cpu: 8.5, mem: 245, hours: 0.4,
                helpers: Array(repeating: "Google Chrome Helper", count: 11), pid: 4520),
            row(7000, "ControlCenter", "", .unknown, cpu: 0.2, mem: 40, hours: 200, dev: false, pid: 301),
            row(45112, "Code Helper (Plugin)", "", .unknown, cpu: 0.4, mem: 90, hours: 50, dev: false, pid: 302),
        ]
        store.parked = [StoppedServer(port: 4000, name: "node server.js", place: "admin-dashboard", cwd: "~/Projects/admin-dashboard",
                                      argv: ["node", "server.js"], path: nil, stoppedAt: .now.addingTimeInterval(-2 * 3600))]
        store.audible = ["4520:9222"]
        store.lastScan = .now
    }

    static func run(store: Store, dir: String) async {
        while store.lastScan == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--appearance"), i + 1 < args.count {
            NSApp.appearance = NSAppearance(named: args[i + 1] == "dark" ? .darkAqua : .aqua)
        }
        let host = NSHostingView(rootView: ListView(store: store).background(Color(nsColor: .windowBackgroundColor)))
        // Off screen, so the pointer cannot leave a row looking hovered.
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 460, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()

        writeIcon(store, "\(dir)/menubar-icon.png")
        await shoot(host, "\(dir)/panel.png")

        // One row with helpers and one without, to check both detail layouts.
        let single = store.visibleRows.first { $0.helperCount == 0 }
        let tree = store.visibleRows.first { $0.helperCount > 0 }
        if single != nil || tree != nil {
            store.expanded = Set([single?.id, tree?.id].compactMap { $0 })
            await shoot(host, "\(dir)/panel-expanded.png")
            store.expanded = []
        }

        store.filter = .other
        await shoot(host, "\(dir)/panel-other.png")
        fflush(stdout)
        exit(0)
    }

    private static func shoot(_ host: NSView, _ path: String) async {
        try? await Task.sleep(for: .seconds(1))
        host.window?.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) \(host.bounds.size)")
    }

    /// The menu bar item at 2x, as a Retina menu bar shows it.
    private static func writeIcon(_ store: Store, _ path: String) {
        let icon = StatusIcon.make(count: store.dev.count, warn: store.warning)
        let size = icon.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
