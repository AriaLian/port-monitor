import AppKit
import ServiceManagement
import SwiftUI

@main
struct PortMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    // A plain constant: the App is created once, and Store is @Observable, so no @State is needed.
    private let store: Store

    init() {
        if CommandLine.arguments.contains("--dump") {
            for l in Scanner.scan().sorted(by: { ($0.isDev ? 0 : 1, $0.port) < ($1.isDev ? 0 : 1, $1.port) }) {
                print([l.isDev ? "dev  " : "other", ":\(l.port)", l.name + (l.helperCount > 0 ? " +\(l.helperCount)" : ""),
                       Format.cpu(l.cpu), Format.memory(l.rssKB), Format.age(l.elapsed), l.place,
                       Format.connections(l.connections), l.clients.keys.sorted().joined(separator: ","),
                       l.origin.map(Format.origin) ?? ""].joined(separator: "\t"))
            }
            print("login item: \(SMAppService.mainApp.status.rawValue) (0 notRegistered, 1 enabled, 2 requiresApproval, 3 notFound)")
            exit(0)
        }
        let demo = CommandLine.arguments.contains("--demo")
        let store = Store(demo: demo)
        if demo { Snapshot.fillDemo(store) }
        self.store = store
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
        if args.contains("--check-copies") {
            MainActor.assumeIsolated { OtherCopies.describe() }
            exit(0)
        }
        // After the first scan has been drawn, so the questions do not hold up the menu bar item.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { OtherCopies.check() }
            LoginItem.registerIfWanted()
        }
    }
}

enum StatusIcon {
    /// The app icon's three rack units in miniature, solid with each status light cut out, then the count.
    /// Smaller than an SF Symbol's box, since solid bars read heavier than outlined glyphs.
    static func make(count: Int, warn: Bool) -> NSImage {
        let color: NSColor = warn ? .systemOrange : .black
        let height: CGFloat = 18
        let rack = NSSize(width: 14, height: 12.2)
        let text = NSAttributedString(string: "\(count)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: color,
        ])
        let t = text.size(), gap: CGFloat = 4
        let image = NSImage(size: NSSize(width: ceil(rack.width + gap + t.width), height: height), flipped: false) { _ in
            let unitHeight: CGFloat = 3.45, spacing = (rack.height - 3 * unitHeight) / 2
            let bottom = (height - rack.height) / 2
            color.setFill()
            for i in 0..<3 {
                let unit = NSRect(x: 0, y: bottom + CGFloat(i) * (unitHeight + spacing), width: rack.width, height: unitHeight)
                let path = NSBezierPath(roundedRect: unit, xRadius: 1.1, yRadius: 1.1)
                // 0.8pt of bar left above and below the light.
                let light = unitHeight - 1.6
                path.append(NSBezierPath(ovalIn: NSRect(x: unit.minX + 1.4, y: unit.midY - light / 2, width: light, height: light)))
                path.windingRule = .evenOdd
                path.fill()
            }
            text.draw(at: NSPoint(x: rack.width + gap, y: (height - t.height) / 2))
            return true
        }
        image.accessibilityDescription = "\(count) dev servers"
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

    private static let registeredPathKey = "loginItemPath"

    /// Registers this copy unless the user unchecked it. When the copy now running sits somewhere else than
    /// the one registered last (another install, a Homebrew upgrade), it re-registers so login opens this one.
    static func registerIfWanted() {
        let path = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        guard path.hasSuffix(".app"), UserDefaults.standard.object(forKey: wantedKey) as? Bool ?? true else { return }
        let moved = UserDefaults.standard.string(forKey: registeredPathKey) != path
        guard moved || SMAppService.mainApp.status != .enabled else { return }
        do {
            if moved && SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(path, forKey: registeredPathKey)
        } catch {
            NSLog("PortMonitor login item: \(error)")
        }
    }
}
