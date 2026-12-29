import Darwin
import Foundation

/// A server stopped from the panel, kept so it can be started again with the same argv, cwd and PATH.
struct StoppedServer: Codable, Identifiable, Hashable {
    var id = UUID()
    let port: Int
    let name: String
    let place: String
    let cwd: String
    let argv: [String]
    let path: String?
    let stoppedAt: Date

    var command: String { argv.joined(separator: " ") }
    var tech: Tech { Tech.detect(executable: argv.first ?? "", command: command, sniff: false) }
    var logPath: String { Launcher.logDirectory + "/port-\(port).log" }
}

enum Launcher {
    static let logDirectory = NSHomeDirectory() + "/Library/Logs/PortMonitor"
    private static let storeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PortMonitor", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("stopped.json")
    }()

    static func load() -> [StoppedServer] {
        guard let data = try? Data(contentsOf: storeURL) else { return [] }
        return (try? JSONDecoder().decode([StoppedServer].self, from: data)) ?? []
    }

    static func save(_ servers: [StoppedServer]) {
        guard let data = try? JSONEncoder().encode(servers) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }

    /// Exact argv and PATH of a running process (KERN_PROCARGS2); ps loses the quoting.
    static func launchInfo(pid: Int32) -> (argv: [String], path: String?)? {
        var argmax: Int32 = 0
        var size = MemoryLayout<Int32>.size
        var mib = [CTL_KERN, KERN_ARGMAX]
        guard sysctl(&mib, 2, &argmax, &size, nil, 0) == 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: Int(argmax))
        size = buf.count
        mib = [CTL_KERN, KERN_PROCARGS2, pid]
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return nil }
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }

        var i = 4
        func next() -> String? {
            let start = i
            while i < size && buf[i] != 0 { i += 1 }
            defer { i += 1 }
            return i > start ? String(decoding: buf[start..<i], as: UTF8.self) : nil
        }
        _ = next()  // exec path
        while i < size && buf[i] == 0 { i += 1 }
        var argv: [String] = []
        while argv.count < argc, i < size { argv.append(next() ?? "") }
        var path: String?
        while i < size, let entry = next() {
            if entry.hasPrefix("PATH=") { path = String(entry.dropFirst(5)) }
        }
        return argv.isEmpty ? nil : (argv, path)
    }

    /// Starts the server detached from this app, output appended to its log.
    static func start(_ s: StoppedServer) throws -> Process {
        try FileManager.default.createDirectory(atPath: logDirectory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: s.logPath) {
            FileManager.default.createFile(atPath: s.logPath, contents: nil)
        }
        let log = try FileHandle(forWritingTo: URL(fileURLWithPath: s.logPath))
        log.seekToEndOfFile()
        log.write(Data("\n--- \(Date()) started by Port Monitor: \(s.command)\n".utf8))

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = s.argv
        p.currentDirectoryURL = URL(fileURLWithPath: s.cwd)
        var env = ProcessInfo.processInfo.environment
        if let path = s.path { env["PATH"] = path }
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = log
        p.standardError = log
        try p.run()
        return p
    }

    static func signalTree(_ pid: Int32, _ sig: Int32) -> Bool {
        let helpers = Scanner.descendants(of: pid)
        guard kill(pid, sig) == 0 else { return false }
        for p in helpers { kill(p, sig) }
        return true
    }
}
