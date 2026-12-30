import AppKit

/// Finds other installs of Port Monitor (a download, a local build, Homebrew's), quits one that is running
/// and offers to remove the rest, so only one copy shows in the menu bar and opens at login.
@MainActor
enum OtherCopies {
    struct Copy {
        let url: URL
        var isHomebrew: Bool { url.path.hasPrefix("/opt/homebrew/") || url.path.hasPrefix("/usr/local/") }
    }

    private static let keptKey = "keptOtherCopies"
    private static let homebrewUninstall = "brew uninstall port-monitor"

    private static var me: URL { Bundle.main.bundleURL.resolvingSymlinksInPath() }

    /// The standard places an install lands; other copies (a build folder, a test copy) are left alone.
    static func installed() -> [Copy] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/Applications/PortMonitor.app",
            home + "/Applications/PortMonitor.app",
            "/opt/homebrew/opt/port-monitor/PortMonitor.app",
            "/usr/local/opt/port-monitor/PortMonitor.app",
        ]
        var seen: Set<String> = [me.path]
        return candidates.compactMap { path in
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard FileManager.default.fileExists(atPath: url.path), seen.insert(url.path).inserted else { return nil }
            return Copy(url: url)
        }
    }

    /// Other running copies that started before this one: at login two copies may start together,
    /// and only the later one quits the other, so one always stays.
    static func olderRunning() -> [NSRunningApplication] {
        let current = NSRunningApplication.current
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { other in
            guard other.processIdentifier != current.processIdentifier else { return false }
            guard let theirs = other.launchDate, let mine = current.launchDate else { return true }
            return theirs <= mine
        }
    }

    private static let checkedInstallKey = "checkedInstall"

    /// This install: where it is, its version and when its binary was written. A new install, an upgrade
    /// or a rebuild changes it, so other copies are looked for once per install rather than on every launch.
    private static var installStamp: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let binary = Bundle.main.executableURL?.path ?? ""
        let written = (try? FileManager.default.attributesOfItem(atPath: binary)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        return "\(me.path)|\(version)|\(Int(written))"
    }

    static func check() {
        // Two running copies can appear at any launch (two login items start together), so this runs every time.
        for other in olderRunning() {
            let path = other.bundleURL?.path ?? "another location"
            other.terminate()
            alert(title: "Another Port Monitor was running",
                  message: "The copy at \(path) was open, so it has been quit. Only one copy runs at a time, so the menu bar shows a single Port Monitor.",
                  buttons: ["OK"])
        }

        let stamp = installStamp
        guard UserDefaults.standard.string(forKey: checkedInstallKey) != stamp else { return }
        UserDefaults.standard.set(stamp, forKey: checkedInstallKey)

        var kept = Set(UserDefaults.standard.stringArray(forKey: keptKey) ?? [])
        for copy in installed() where !kept.contains(copy.url.path) {
            let choice: NSApplication.ModalResponse
            if copy.isHomebrew {
                choice = alert(title: "Port Monitor is also installed with Homebrew",
                               message: "This copy runs from \(me.path), and Homebrew has another at \(copy.url.path). Uninstall that one with:\n\n\(homebrewUninstall)",
                               buttons: ["Copy Uninstall Command", "Keep Both"])
                if choice == .alertFirstButtonReturn {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(homebrewUninstall, forType: .string)
                }
            } else {
                choice = alert(title: "Another copy of Port Monitor is installed",
                               message: "This copy runs from \(me.path), and there is another at \(copy.url.path). Move that one to the Trash?",
                               buttons: ["Move to Trash", "Keep Both"])
                if choice == .alertFirstButtonReturn {
                    NSWorkspace.shared.recycle([copy.url]) { _, error in
                        if let error { NSLog("PortMonitor: could not move \(copy.url.path) to the Trash: \(error)") }
                    }
                }
            }
            if choice == .alertSecondButtonReturn {
                kept.insert(copy.url.path)
                UserDefaults.standard.set(Array(kept), forKey: keptKey)
            }
        }
    }

    /// `--check-copies`: prints what `check` would act on, without quitting or asking anything.
    static func describe() {
        print("this copy: \(me.path)")
        let stamp = installStamp
        print("install stamp: \(stamp) (\(UserDefaults.standard.string(forKey: checkedInstallKey) == stamp ? "already checked" : "first launch, would check"))")
        for other in olderRunning() { print("would quit running copy: pid \(other.processIdentifier) at \(other.bundleURL?.path ?? "?")") }
        let kept = Set(UserDefaults.standard.stringArray(forKey: keptKey) ?? [])
        for copy in installed() {
            print("installed copy: \(copy.url.path) (\(copy.isHomebrew ? "Homebrew" : "download or build"))\(kept.contains(copy.url.path) ? ", kept" : "")")
        }
    }

    @discardableResult
    private static func alert(title: String, message: String, buttons: [String]) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert.runModal()
    }
}
