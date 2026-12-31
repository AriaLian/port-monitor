import Darwin
import Foundation

struct Listener: Identifiable, Hashable {
    var id: String { "\(pid):\(port)" }
    let pid: Int32
    let port: Int
    let address: String
    let name: String
    let uid: uid_t
    /// The listener's own process followed by its descendants.
    let processes: [ProcessUsage]
    let elapsed: TimeInterval
    let command: String
    let executable: String
    let cwd: String
    let place: String
    let isDev: Bool
    /// Established connections accepted on this port, one per client socket.
    let peers: [Peer]
    let tech: Tech
    /// Dev listeners only.
    let origin: Origin?

    var connections: Int { peers.count }
    /// Client apps on this Mac and how many connections each holds.
    var clients: [String: Int] { Dictionary(peers.compactMap { $0.app }.map { ($0, 1) }, uniquingKeysWith: +) }
    var cpu: Double { processes.reduce(0) { $0 + $1.cpu } }
    var rssKB: Int { processes.reduce(0) { $0 + $1.rssKB } }
    var helperCount: Int { processes.count - 1 }
}

/// The client end of one accepted connection: its address, and its process when it runs on this Mac.
struct Peer: Hashable {
    let host: String
    let port: Int
    let pid: Int32?
    let app: String?
    let executable: String
    /// False for a connection from another device.
    let isLocal: Bool
}

struct ProcessUsage: Hashable {
    let pid: Int32
    let name: String
    let cpu: Double
    let rssKB: Int
}

enum Scanner {
    static func scan() -> [Listener] {
        let sockets = listeningSockets()
        let procs = allProcesses()
        let children = childMap(procs.mapValues(\.ppid))
        let conns = establishedConnections()
        let me = getpid()
        var exes: [Int32: String] = [:]
        var cwds: [Int32: String] = [:]
        func exe(_ pid: Int32) -> String {
            if let e = exes[pid] { return e }
            let e = executablePath(pid)
            exes[pid] = e
            return e
        }
        return sockets.compactMap { s in
            guard s.pid != me, let p = procs[s.pid] else { return nil }
            let cwd = cwds[s.pid] ?? workingDirectory(s.pid)
            cwds[s.pid] = cwd
            let tree = [s.pid] + descendants(of: s.pid, children)
            let usage = tree.compactMap { pid in
                procs[pid].map {
                    ProcessUsage(pid: pid, name: displayName(exe: exe(pid), command: $0.command), cpu: $0.cpu,
                                 rssKB: footprintKB(pid) ?? $0.rssKB)
                }
            }
            let pids = Set(tree)
            let dev = isDev(uid: p.uid, exe: exe(s.pid), cwd: cwd, command: p.command)
            let accepted = conns.filter { pids.contains($0.pid) && $0.localPort == s.port }
            let peers = accepted.map { a -> Peer in
                // The client's own socket, if it is on this Mac: its local port is our remote port.
                let client = conns.first { $0.localPort == a.remotePort && $0.remotePort == s.port && !pids.contains($0.pid) }
                return Peer(host: a.remoteHost, port: a.remotePort, pid: client?.pid, app: client.map { appName($0.name) },
                            executable: client.map { exe($0.pid) } ?? "",
                            isLocal: client != nil || loopback.contains(a.remoteHost))
            }
            .sorted { ($0.app ?? $0.host, $0.port) < ($1.app ?? $1.host, $1.port) }
            return Listener(
                pid: s.pid, port: s.port, address: s.address,
                name: p.command.contains("--headless") ? "Headless Chrome" : usage.first?.name ?? "?", uid: p.uid,
                processes: usage, elapsed: p.elapsed,
                command: p.command, executable: exe(s.pid), cwd: cwd,
                place: shortPath(cwd),
                isDev: dev,
                peers: peers,
                tech: Tech.detect(executable: exe(s.pid), command: p.command, sniff: dev),
                origin: dev ? origin(of: p.ppid, procs, exe) : nil)
        }
    }

    // MARK: lsof / ps

    private struct Socket { let pid: Int32; let port: Int; let address: String }

    private static func listeningSockets() -> [Socket] {
        let text = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpn", "-w"])
        var result: [Socket] = []
        var seen = Set<String>()
        var pid: Int32 = 0
        for line in text.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = line.dropFirst()
            if tag == "p" {
                pid = Int32(value) ?? 0
            } else if tag == "n", let colon = value.lastIndex(of: ":"),
                      let port = Int(value[value.index(after: colon)...]),
                      seen.insert("\(pid):\(port)").inserted {
                result.append(Socket(pid: pid, port: port, address: String(value[..<colon])))
            }
        }
        return result
    }

    private struct ProcInfo { let ppid: Int32; let uid: uid_t; let cpu: Double; let rssKB: Int; let elapsed: TimeInterval; let command: String }

    /// The nearest AI agent session up the parent chain, else the direct parent.
    private static func origin(of parent: Int32, _ procs: [Int32: ProcInfo], _ exe: (Int32) -> String) -> Origin? {
        guard parent > 1, let direct = procs[parent] else {
            return Origin(agent: nil, pid: parent, command: "", place: "", title: nil, orphaned: true)
        }
        var pid = parent
        for _ in 0..<32 {
            guard pid > 1, let p = procs[pid] else { break }
            let name = ((exe(pid).isEmpty ? String(p.command.split(separator: " ").first ?? "") : exe(pid)) as NSString)
                .lastPathComponent.lowercased()
            if let agent = AgentSessions.agents[name] {
                let cwd = workingDirectory(pid)
                let title = name == "claude"
                    ? AgentSessions.title(command: p.command, cwd: cwd, started: Date(timeIntervalSinceNow: -p.elapsed)) : nil
                return Origin(agent: agent, pid: pid, command: p.command, place: shortPath(cwd), title: title, orphaned: false)
            }
            pid = p.ppid
        }
        return Origin(agent: nil, pid: parent, command: direct.command, place: "", title: nil, orphaned: false)
    }

    private static func allProcesses() -> [Int32: ProcInfo] {
        let text = run("/bin/ps", ["-Ao", "pid=,ppid=,uid=,%cpu=,rss=,etime=,command="])
        var map: [Int32: ProcInfo] = [:]
        for line in text.split(separator: "\n") {
            let f = line.trimmingCharacters(in: .whitespaces)
                .split(separator: " ", maxSplits: 6, omittingEmptySubsequences: true)
            guard f.count == 7, let pid = Int32(f[0]) else { continue }
            map[pid] = ProcInfo(
                ppid: Int32(f[1]) ?? 0, uid: uid_t(f[2]) ?? 0, cpu: Double(f[3]) ?? 0, rssKB: Int(f[4]) ?? 0,
                elapsed: parseEtime(f[5]), command: f[6].trimmingCharacters(in: .whitespaces))
        }
        return map
    }

    private struct Connection { let pid: Int32; let name: String; let localPort: Int; let remoteHost: String; let remotePort: Int }
    private static let loopback: Set<String> = ["127.0.0.1", "[::1]", "localhost"]

    private static func establishedConnections() -> [Connection] {
        let text = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:ESTABLISHED", "-Fpcn", "-w"])
        var result: [Connection] = []
        var pid: Int32 = 0
        var name = ""
        for line in text.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = line.dropFirst()
            switch tag {
            case "p": pid = Int32(value) ?? 0
            case "c": name = String(value)
            case "n":
                let ends = value.components(separatedBy: "->")
                guard ends.count == 2, let local = port(of: ends[0]), let remote = port(of: ends[1]) else { continue }
                let host = String(ends[1][..<(ends[1].lastIndex(of: ":") ?? ends[1].endIndex)])
                result.append(Connection(pid: pid, name: name, localPort: local, remoteHost: host, remotePort: remote))
            default: break
            }
        }
        return result
    }

    /// "Google Chrome Helper (Aperitif)" -> "Google Chrome"
    private static func appName(_ name: String) -> String {
        name.range(of: " Helper").map { String(name[..<$0.lowerBound]) } ?? name
    }

    private static func port(of endpoint: String) -> Int? {
        endpoint.lastIndex(of: ":").flatMap { Int(endpoint[endpoint.index(after: $0)...]) }
    }

    /// ps etime: [[dd-]hh:]mm:ss
    static func parseEtime(_ s: Substring) -> TimeInterval {
        var days = 0.0
        var rest = s
        if let dash = rest.firstIndex(of: "-") {
            days = Double(rest[..<dash]) ?? 0
            rest = rest[rest.index(after: dash)...]
        }
        let secs = rest.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        return days * 86400 + secs
    }

    static func descendants(of root: Int32) -> [Int32] {
        var parents: [Int32: Int32] = [:]
        for line in run("/bin/ps", ["-A", "-o", "pid=,ppid="]).split(separator: "\n") {
            let f = line.split(separator: " ")
            guard f.count == 2, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { continue }
            parents[pid] = ppid
        }
        return descendants(of: root, childMap(parents))
    }

    private static func childMap(_ parents: [Int32: Int32]) -> [Int32: [Int32]] {
        var children: [Int32: [Int32]] = [:]
        for (pid, ppid) in parents { children[ppid, default: []].append(pid) }
        for key in children.keys { children[key]?.sort() }
        return children
    }

    private static func descendants(of root: Int32, _ children: [Int32: [Int32]]) -> [Int32] {
        var out: [Int32] = []
        var stack = [root]
        while let p = stack.popLast() {
            for c in children[p] ?? [] { out.append(c); stack.append(c) }
        }
        return out
    }

    static func isListening(pid: Int32, port: Int) -> Bool {
        let out = run("/usr/sbin/lsof", ["-nP", "-a", "-p", "\(pid)", "-iTCP:\(port)", "-sTCP:LISTEN", "-t", "-w"])
        return !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func run(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: libproc

    private static func executablePath(_ pid: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    }

    /// Activity Monitor's "Memory": excludes shared pages, so a process tree can be summed without double counting.
    private static func footprintKB(_ pid: Int32) -> Int? {
        var info = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return ok == 0 ? Int(info.ri_phys_footprint / 1024) : nil
    }

    private static func workingDirectory(_ pid: Int32) -> String {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return "" }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
    }

    // MARK: classification

    private static let home = NSHomeDirectory()

    /// Chrome started by a script (Puppeteer, a test runner) rather than by hand.
    static func isAutomationBrowser(_ command: String) -> Bool {
        command.contains("--headless") || command.contains("--remote-debugging-port")
    }

    private static func isDev(uid: uid_t, exe: String, cwd: String, command: String) -> Bool {
        if uid != getuid() { return false }
        if isAutomationBrowser(command) { return true }
        if cwd.isEmpty || cwd == "/" { return false }
        let systemPrefixes = ["/Applications/", home + "/Applications/", "/System/", "/usr/libexec/", "/usr/sbin/", "/Library/Apple/"]
        if systemPrefixes.contains(where: exe.hasPrefix) { return false }
        if (exe as NSString).lastPathComponent == "claude" || exe.contains("/.vscode/extensions/") { return false }
        return true
    }

    private static let interpreters = ["node", "python", "bun", "deno", "ruby", "php"]

    private static func displayName(exe: String, command: String) -> String {
        var base = (exe as NSString).lastPathComponent
        if base.isEmpty { base = command.split(separator: " ").first.map { ($0 as NSString).lastPathComponent } ?? "?" }
        let lower = base.lowercased()
        guard interpreters.contains(where: lower.hasPrefix) else { return base }
        let args = command.split(separator: " ").dropFirst().map(String.init)
        if let m = args.firstIndex(of: "-m"), m + 1 < args.count { return "\(lower) -m \(args[m + 1])" }
        if let script = args.first(where: { !$0.hasPrefix("-") }) {
            return "\(lower) \((script as NSString).lastPathComponent)"
        }
        return lower
    }

    /// ~/Projects/<repo>/.../worktrees/<name>/... -> "repo / name"; the folder is the `projectsDir` default.
    static func shortPath(_ path: String) -> String {
        let dir = UserDefaults.standard.string(forKey: "projectsDir") ?? "~/Projects"
        let projects = (dir as NSString).expandingTildeInPath + "/"
        guard path.hasPrefix(projects) else {
            return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        }
        let parts = path.dropFirst(projects.count).split(separator: "/").map(String.init)
        guard let repo = parts.first else { return path }
        if let i = parts.firstIndex(of: "worktrees"), i + 1 < parts.count { return "\(repo) / \(parts[i + 1])" }
        return repo
    }
}
