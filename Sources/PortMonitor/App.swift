import AppKit
import ServiceManagement
import SwiftUI

@main
struct PortMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store: Store

    init() {
        if CommandLine.arguments.contains("--dump") {
            for l in Scanner.scan().sorted(by: { ($0.isDev ? 0 : 1, $0.port) < ($1.isDev ? 0 : 1, $1.port) }) {
                print([l.isDev ? "dev  " : "other", ":\(l.port)", l.name + (l.helperCount > 0 ? " +\(l.helperCount)" : ""),
                       Format.cpu(l.cpu), Format.memory(l.rssKB), Format.age(l.elapsed), l.place,
                       Format.connections(l.connections), l.clients.keys.sorted().joined(separator: ",")].joined(separator: "\t"))
            }
            print("login item: \(SMAppService.mainApp.status.rawValue) (0 notRegistered, 1 enabled, 2 requiresApproval, 3 notFound)")
            exit(0)
        }
        let demo = CommandLine.arguments.contains("--demo")
        let store = Store(demo: demo)
        if demo { Snapshot.fillDemo(store) }
        _store = State(initialValue: store)
        AppDelegate.store = store
    }

    var body: some Scene {
        MenuBarExtra {
            ListView(store: store)
        } label: {
            Image(nsImage: StatusIcon.make(count: store.dev.count, warn: store.warning))
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var store: Store?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count, let store = Self.store {
            Task { @MainActor in await Snapshot.run(store: store, dir: args[i + 1]) }
            return
        }
        LoginItem.registerIfWanted()
    }
}

enum StatusIcon {
    static func make(count: Int, warn: Bool) -> NSImage {
        let color: NSColor = warn ? .systemOrange : .black
        let height: CGFloat = 18
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        let symbol = NSImage(systemSymbolName: "server.rack", accessibilityDescription: "Dev servers")?
            .withSymbolConfiguration(config) ?? NSImage()
        let text = NSAttributedString(string: "\(count)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: color,
        ])
        let s = symbol.size, t = text.size(), gap: CGFloat = 4
        let image = NSImage(size: NSSize(width: ceil(s.width + gap + t.width), height: height), flipped: false) { _ in
            symbol.draw(in: NSRect(x: 0, y: (height - s.height) / 2, width: s.width, height: s.height))
            text.draw(at: NSPoint(x: s.width + gap, y: (height - t.height) / 2))
            return true
        }
        // Template keeps the normal state in step with the menu bar's own colour; the warning keeps its orange.
        image.isTemplate = !warn
        return image
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) throws {
        UserDefaults.standard.set(on, forKey: wantedKey)
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    static let wantedKey = "openAtLogin"

    /// Re-registers on every launch unless the user unchecked it, so a reinstalled bundle stays a login item.
    static func registerIfWanted() {
        guard Bundle.main.bundlePath.hasSuffix(".app"),
              UserDefaults.standard.object(forKey: wantedKey) as? Bool ?? true,
              SMAppService.mainApp.status != .enabled else { return }
        do { try SMAppService.mainApp.register() } catch { NSLog("PortMonitor login item: \(error)") }
    }
}
