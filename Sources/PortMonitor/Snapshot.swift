import AppKit
import SwiftUI

/// `--snapshot <dir>`: draws the panel's view on live data into PNGs and quits (MenuBarExtra can't be opened from code).
@MainActor
enum Snapshot {
    static func run(store: Store, dir: String) async {
        while store.lastScan == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let host = NSHostingView(rootView: ListView(store: store).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 460, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()

        writeIcon(store, "\(dir)/menubar-icon.png")
        await shoot(host, "\(dir)/panel.png")

        store.showOther = true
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

    private static func writeIcon(_ store: Store, _ path: String) {
        let icon = StatusIcon.make(count: store.dev.count, warn: store.warning)
        guard let tiff = icon.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
