import Darwin
import Foundation

struct Listener: Identifiable, Hashable {
    var id: String { "\(pid):\(port)" }
    let pid: Int32
    let port: Int
    let address: String
    let name: String
    let uid: uid_t
    let cpu: Double
    let rssKB: Int
    let elapsed: TimeInterval
    let command: String
    let executable: String
    let cwd: String
    let place: String
    let isDev: Bool
}

enum Scanner {
    static func scan() -> [Listener] {
        let sockets = listeningSockets()
        let info = processInfo(Array(Set(sockets.map(\.pid))))
        let me = getpid()
        var exes: [Int32: String] = [:]
        var cwds: [Int32: String] = [:]
        return sockets.compactMap { s in
            guard s.pid != me, let p = info[s.pid] else { return nil }
            let exe = exes[s.pid] ?? executablePath(s.pid)
            let cwd = cwds[s.pid] ?? workingDirectory(s.pid)
            exes[s.pid] = exe
            cwds[s.pid] = cwd
            return Listener(
                pid: s.pid, port: s.port, address: s.address,
                name: displayName(exe: exe, command: p.command),
                uid: p.uid, cpu: p.cpu, rssKB: p.rssKB, elapsed: p.elapsed,
                command: p.command, executable: exe, cwd: cwd,
                place: shortPath(cwd),
                isDev: isDev(uid: p.uid, exe: exe, cwd: cwd))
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

    private struct ProcInfo { let uid: uid_t; let cpu: Double; let rssKB: Int; let elapsed: TimeInterval; let command: String }

    private static func processInfo(_ pids: [Int32]) -> [Int32: ProcInfo] {
        guard !pids.isEmpty else { return [:] }
        let list = pids.map(String.init).joined(separator: ",")
        let text = run("/bin/ps", ["-o", "pid=,uid=,%cpu=,rss=,etime=,command=", "-p", list])
        var map: [Int32: ProcInfo] = [:]
        for line in text.split(separator: "\n") {
            let f = line.trimmingCharacters(in: .whitespaces)
                .split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard f.count == 6, let pid = Int32(f[0]) else { continue }
            map[pid] = ProcInfo(
                uid: uid_t(f[1]) ?? 0, cpu: Double(f[2]) ?? 0, rssKB: Int(f[3]) ?? 0,
                elapsed: parseEtime(f[4]), command: f[5].trimmingCharacters(in: .whitespaces))
        }
        return map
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
        var children: [Int32: [Int32]] = [:]
        for line in run("/bin/ps", ["-A", "-o", "pid=,ppid="]).split(separator: "\n") {
            let f = line.split(separator: " ")
            guard f.count == 2, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { continue }
            children[ppid, default: []].append(pid)
        }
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

    private static func isDev(uid: uid_t, exe: String, cwd: String) -> Bool {
        if uid != getuid() || cwd.isEmpty || cwd == "/" { return false }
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

    /// ~/Projects/<repo>/.../worktrees/<name>/... -> "repo / name"
    static func shortPath(_ path: String) -> String {
        let projects = home + "/Projects/"
        guard path.hasPrefix(projects) else {
            return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        }
        let parts = path.dropFirst(projects.count).split(separator: "/").map(String.init)
        guard let repo = parts.first else { return path }
        if let i = parts.firstIndex(of: "worktrees"), i + 1 < parts.count { return "\(repo) / \(parts[i + 1])" }
        return repo
    }
}
