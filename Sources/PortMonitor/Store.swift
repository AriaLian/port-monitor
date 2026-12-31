import AppKit
import CoreAudio
import Observation

enum SortKey: String, CaseIterable, Identifiable {
    case port = "Port", cpu = "CPU", memory = "Mem", age = "Age"
    var id: Self { self }
}

enum ListFilter: Hashable {
    case all, group(ListenerGroup), other

    var title: String {
        switch self {
        case .all: return "All"
        case .group(let g): return g.rawValue
        case .other: return "Other"
        }
    }
}

enum StopState: Equatable {
    case confirming(helpers: Int, later: Bool)
    case stopping
    case stillRunning
    case failed(String)
}

enum StartState: Equatable {
    case starting
    case failed(String)
}

struct FreedPort: Identifiable {
    let id = UUID()
    let port: Int
    let name: String
    let place: String
    let at: Date
}

@MainActor @Observable
final class Store {
    // `defaults write local.port-monitor ageLimitHours 24` / `cpuLimit 80` to change the warning.
    static var ageLimit: TimeInterval { setting("ageLimitHours", 48) * 3600 }
    static var cpuLimit: Double { setting("cpuLimit", 50) }
    private static func setting(_ key: String, _ fallback: Double) -> Double {
        UserDefaults.standard.object(forKey: key) == nil ? fallback : UserDefaults.standard.double(forKey: key)
    }
    static let openInterval = 3.0
    static let backgroundInterval = 30.0

    var listeners: [Listener] = []
    var sort: SortKey = .port
    var ascending = true
    var stopStates: [String: StopState] = [:]
    var freed: [FreedPort] = []
    var parked: [StoppedServer] = Launcher.load() { didSet { if !demo { Launcher.save(parked) } } }
    var startStates: [UUID: StartState] = [:]
    var lastScan: Date?
    var loginEnabled = LoginItem.isEnabled
    /// Dev rows whose processes are playing sound.
    var audible: Set<String> = []
    /// ProcessMute per muted dev row.
    private var mutes: [String: AnyObject] = [:]
    var muteErrors: [String: String] = [:]
    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            if isOpen { loginEnabled = LoginItem.isEnabled }
            restartLoop()
        }
    }

    private var loop: Task<Void, Never>?
    private var scanning = false
    /// Sample data for README screenshots: no scanning, nothing saved.
    private let demo: Bool

    init(demo: Bool = false) {
        self.demo = demo
        // --demo draws the README screenshots, which must not show this Mac's switch.
        muteAll = !demo && UserDefaults.standard.bool(forKey: "muteAll")
        restartLoop()
        pollAudio()
    }

    var dev: [Listener] {
        let rows = listeners.filter(\.isDev)
        func value(_ l: Listener) -> Double {
            switch sort {
            case .port: return Double(l.port)
            case .cpu: return l.cpu
            case .memory: return Double(l.rssKB)
            case .age: return l.elapsed
            }
        }
        return rows.sorted { a, b in
            let va = value(a), vb = value(b)
            if va != vb { return ascending ? va < vb : va > vb }
            return a.port < b.port
        }
    }

    /// Clicking the current column reverses it; another column starts ascending for Port, descending otherwise.
    func setSort(_ key: SortKey) {
        if sort == key {
            ascending.toggle()
        } else {
            sort = key
            ascending = key == .port
        }
    }

    var other: [Listener] { listeners.filter { !$0.isDev }.sorted { $0.port < $1.port } }

    // MARK: search and groups

    // MARK: view state
    // Held here, not in SwiftUI's @State: in the macOS 27 SDK @State is a macro whose plugin ships with Xcode only,
    // so a Command Line Tools build fails on it, while @Observable's plugin is there.

    var contentHeight: CGFloat = 0
    var contentWidth: CGFloat = 0
    /// The whole panel's height, which its window is sized to.
    var panelHeight: CGFloat = 0
    var hoveredRow: String?
    var hoveredControl: String?
    /// The row whose command was just copied, for the "Copied" hint.
    var copiedCommand: String?

    /// Entering the next row before leaving the last must not clear the new one.
    func hover(row id: String, _ inside: Bool) {
        if inside { hoveredRow = id } else if hoveredRow == id { hoveredRow = nil }
    }

    func hover(control id: String, _ inside: Bool) {
        if inside { hoveredControl = id } else if hoveredControl == id { hoveredControl = nil }
    }

    var query = ""
    var filter: ListFilter = .all
    /// Rows showing their details (Listener.id).
    var expanded: Set<String> = []

    func toggleExpanded(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    private func matches(_ fields: [String]) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || fields.contains { $0.lowercased().contains(q) }
    }

    private func matches(_ l: Listener) -> Bool {
        matches([String(l.port), String(l.pid), l.name, l.place, l.command, l.tech.slug ?? ""])
    }

    private func rows(for f: ListFilter) -> [Listener] {
        switch f {
        case .all: return dev.filter(matches)
        case .group(let g): return dev.filter { $0.tech.group == g && matches($0) }
        case .other: return other.filter(matches)
        }
    }

    /// The rows under the selected filter, matching the search.
    var visibleRows: [Listener] { rows(for: filter) }

    /// Servers stopped for later go under the filter of what they run; Other never holds any.
    private func parked(for f: ListFilter) -> [StoppedServer] {
        let matching = parked.filter { matches([String($0.port), $0.name, $0.place, $0.command]) }
        switch f {
        case .all: return matching
        case .group(let g): return matching.filter { $0.tech.group == g }
        case .other: return []
        }
    }

    /// Filters that have rows under the current search, with their counts; the selected one always stays.
    /// All counts the other listeners too, which it lists in a section collapsed by default.
    var filters: [(filter: ListFilter, count: Int)] {
        let all: [ListFilter] = [.all] + ListenerGroup.allCases.map { .group($0) } + [.other]
        return all.compactMap { f in
            let n = rows(for: f).count + parked(for: f).count + (f == .all ? rows(for: .other).count : 0)
            return n > 0 || f == .all || f == filter ? (f, n) : nil
        }
    }

    var showOtherInAll = false
    var laterCollapsed = false
    var otherInAll: [Listener] { filter == .all ? rows(for: .other) : [] }

    var visibleParked: [StoppedServer] { parked(for: filter) }
    var warning: Bool { dev.contains { isOld($0) || isBusy($0) } }
    func isOld(_ l: Listener) -> Bool { l.elapsed > Self.ageLimit }
    func isBusy(_ l: Listener) -> Bool { l.cpu >= Self.cpuLimit }

    private func restartLoop() {
        loop?.cancel()
        guard !demo else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let interval = self.isOpen ? Self.openInterval : Self.backgroundInterval
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func refresh() async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        let result = await Task.detached { Scanner.scan() }.value
        listeners = result
        lastScan = .now
        freed.removeAll { $0.at.timeIntervalSinceNow < -120 }
        let ids = Set(result.map(\.id))
        stopStates = stopStates.filter { ids.contains($0.key) }
        let audio = await Task.detached { AudioProcesses.all() }.value
        updateAudio(audio)
    }

    // MARK: mute

    func isMuted(_ l: Listener) -> Bool { mutes[l.id] != nil }

    private func audioObjects(_ l: Listener, _ audio: [AudioProcesses.Entry]) -> (all: Set<AudioObjectID>, playing: Bool) {
        let pids = Set(l.processes.map(\.pid))
        let mine = audio.filter { pids.contains($0.pid) }
        return (Set(mine.map(\.object)), mine.contains { $0.playing })
    }

    private func updateAudio(_ audio: [AudioProcesses.Entry]) {
        let rows = Dictionary(dev.map { ($0.id, audioObjects($0, audio)) }, uniquingKeysWith: { a, _ in a })
        audible = Set(rows.filter { $0.value.playing }.map(\.key))
        muteErrors = muteErrors.filter { rows[$0.key] != nil }
        settledAudio = Set(audio.filter(\.playing).map(\.pid))
        handMuted.formIntersection(rows.keys)
        unmutedByHand.formIntersection(rows.keys)
        guard #available(macOS 14.2, *) else { return }
        for (id, current) in mutes {
            guard let objects = rows[id]?.all, !objects.isEmpty else { mutes[id] = nil; continue }
            // Helpers come and go: tap the new set before letting go of the old one, so nothing leaks out.
            if let mute = current as? ProcessMute, mute.objects != objects {
                mutes[id] = (try? ProcessMute(objects: objects)) ?? mute
            }
        }
        if muteAll {
            // A failed row is not retried on every refresh.
            for id in audible where mutes[id] == nil && !unmutedByHand.contains(id) && muteErrors[id] == nil {
                if let objects = rows[id]?.all { mute(id, objects) }
            }
        }
    }

    /// Mutes every dev server that plays sound, now and as others start; off unmutes the ones it muted.
    var muteAll = false {
        didSet {
            guard muteAll != oldValue else { return }
            UserDefaults.standard.set(muteAll, forKey: "muteAll")
            unmutedByHand = []
            muteErrors = [:]
            if muteAll {
                Task { await refresh() }
            } else {
                mutes = mutes.filter { handMuted.contains($0.key) }
            }
            pollAudio()
        }
    }
    /// Pids playing at the last refresh, each muted, left playing or outside every dev row.
    private var settledAudio: Set<pid_t> = []
    private var audioPoll: Task<Void, Never>?

    /// With the panel closed a scan runs every 30 s; while Mute all is on, a pid that starts playing rescans at once.
    private func pollAudio() {
        audioPoll?.cancel()
        guard muteAll, !demo else { return }
        audioPoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                let playing = await Task.detached { AudioProcesses.all().filter(\.playing).map(\.pid) }.value
                if !Set(playing).isSubset(of: self.settledAudio) { await self.refresh() }
            }
        }
    }
    /// Rows muted with their own button, which Mute all leaves alone when switched off.
    private var handMuted: Set<String> = []
    /// Rows unmuted with their own button while Mute all is on, which it then leaves playing.
    private var unmutedByHand: Set<String> = []

    func toggleMute(_ l: Listener) {
        if mutes[l.id] != nil {
            mutes[l.id] = nil
            handMuted.remove(l.id)
            if muteAll { unmutedByHand.insert(l.id) }
            return
        }
        let objects = audioObjects(l, AudioProcesses.all()).all
        guard !objects.isEmpty else { return }
        if mute(l.id, objects) {
            handMuted.insert(l.id)
            unmutedByHand.remove(l.id)
        }
    }

    @discardableResult private func mute(_ id: String, _ objects: Set<AudioObjectID>) -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        do {
            mutes[id] = try ProcessMute(objects: objects)
            muteErrors[id] = nil
            return true
        } catch let failure as ProcessMute.Failure {
            muteErrors[id] = "Could not mute: \(failure.step) failed (\(failure.status))"
        } catch {
            muteErrors[id] = "Could not mute: \(error)"
        }
        return false
    }

    // MARK: stop

    func requestStop(_ l: Listener, later: Bool) {
        Task {
            let helpers = await Task.detached { Scanner.descendants(of: l.pid).count }.value
            stopStates[l.id] = .confirming(helpers: helpers, later: later)
        }
    }

    func cancelStop(_ l: Listener) { stopStates[l.id] = nil }

    func confirmStop(_ l: Listener, later: Bool) {
        stopStates[l.id] = .stopping
        Task {
            let result = await Task.detached { () -> Result<(argv: [String], path: String?)?, StopError> in
                // Guard against pid reuse since the last scan.
                guard Scanner.isListening(pid: l.pid, port: l.port) else { return .failure(StopError("no longer listening")) }
                let info = later ? Launcher.launchInfo(pid: l.pid) : nil
                if later && info == nil { return .failure(StopError("could not read its command line")) }
                guard Launcher.signalTree(l.pid, SIGTERM) else { return .failure(StopError(String(cString: strerror(errno)))) }
                return .success(info)
            }.value
            let info: (argv: [String], path: String?)?
            switch result {
            case .failure(let error): stopStates[l.id] = .failed(error.message); return
            case .success(let value): info = value
            }
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(300))
                let still = await Task.detached { Scanner.isListening(pid: l.pid, port: l.port) }.value
                if !still {
                    stopStates[l.id] = nil
                    if let info {
                        parked.removeAll { $0.port == l.port && $0.cwd == l.cwd }
                        parked.insert(StoppedServer(port: l.port, name: l.name, place: l.place, cwd: l.cwd,
                                                    argv: info.argv, path: info.path, stoppedAt: .now), at: 0)
                    } else {
                        freed.insert(FreedPort(port: l.port, name: l.name, place: l.place, at: .now), at: 0)
                    }
                    await refresh()
                    return
                }
            }
            stopStates[l.id] = .stillRunning
        }
    }

    // MARK: start again

    func start(_ s: StoppedServer) {
        if listeners.contains(where: { $0.port == s.port }) {
            startStates[s.id] = .failed("port \(s.port) is in use")
            return
        }
        startStates[s.id] = .starting
        Task {
            let process: Process
            do { process = try Launcher.start(s) } catch {
                startStates[s.id] = .failed(error.localizedDescription)
                return
            }
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(500))
                let up = await Task.detached { Scanner.isListening(pid: process.processIdentifier, port: s.port) }.value
                if up || listeners.contains(where: { $0.port == s.port }) {
                    startStates[s.id] = nil
                    parked.removeAll { $0.id == s.id }
                    await refresh()
                    return
                }
                if !process.isRunning {
                    startStates[s.id] = .failed("exited (\(process.terminationStatus)), see log")
                    return
                }
                await refresh()
            }
            startStates[s.id] = .failed("not listening after 30 s, see log")
        }
    }

    func forget(_ s: StoppedServer) {
        parked.removeAll { $0.id == s.id }
        startStates[s.id] = nil
    }

    func dismissFreed(_ f: FreedPort) { freed.removeAll { $0.id == f.id } }

    struct StopError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    func setLogin(_ on: Bool) {
        do { try LoginItem.set(on) } catch { NSLog("PortMonitor login item: \(error)") }
        loginEnabled = LoginItem.isEnabled
    }
}
