import Foundation

/// Who started a listener: the AI agent session up its parent chain if there is one, else its direct parent.
struct Origin: Hashable {
    let agent: String?
    let pid: Int32
    let command: String
    let place: String
    /// The Claude Code conversation's title, from its transcript.
    let title: String?
    /// The direct parent has exited, so the listener now belongs to launchd.
    let orphaned: Bool
}

enum AgentSessions {
    static let agents = ["claude": "Claude Code", "codex": "Codex"]

    private static let lock = NSLock()
    private static var titles: [String: (modified: Date, title: String?)] = [:]

    /// A Claude Code process names its conversation with --resume=<id> or --session-id=<id>;
    /// the transcript under ~/.claude/projects holds the conversation's ai-title records, the latest last.
    /// A session started fresh names none, so the transcript created within two minutes of the process stands in.
    static func title(command: String, cwd: String, started: Date) -> String? {
        let file = sessionID(command).flatMap(transcript) ?? transcript(cwd: cwd, createdNear: started)
        guard let file,
              let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        else { return nil }
        let id = file.path
        lock.lock()
        if let cached = titles[id], cached.modified == modified { lock.unlock(); return cached.title }
        lock.unlock()
        let title = latestTitle(in: file)
        lock.lock()
        titles[id] = (modified, title)
        lock.unlock()
        return title
    }

    private static func sessionID(_ command: String) -> String? {
        let words = command.split(separator: " ").map(String.init)
        for (i, word) in words.enumerated() {
            for flag in ["--resume", "--session-id"] {
                if word.hasPrefix(flag + "=") { return String(word.dropFirst(flag.count + 1)) }
                if word == flag, i + 1 < words.count { return words[i + 1] }
            }
        }
        return nil
    }

    private static var projects: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }

    /// Claude Code keeps a folder's transcripts under its path with every other character turned into "-".
    private static func transcript(cwd: String, createdNear started: Date) -> URL? {
        let slug = String(cwd.map { $0.isLetter || $0.isNumber ? $0 : "-" })
        let folder = projects.appendingPathComponent(slug)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let dated = files.filter { $0.pathExtension == "jsonl" }.compactMap { url -> (URL, TimeInterval)? in
            guard let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate else { return nil }
            return (url, abs(created.timeIntervalSince(started)))
        }
        guard let best = dated.min(by: { $0.1 < $1.1 }), best.1 < 120 else { return nil }
        return best.0
    }

    private static func transcript(_ id: String) -> URL? {
        let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        return folders.map { $0.appendingPathComponent(id + ".jsonl") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static func latestTitle(in file: URL) -> String? {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped),
              let key = "\"aiTitle\":\"".data(using: .utf8),
              let found = data.range(of: key, options: .backwards) else { return nil }
        // Read the JSON string after the key up to its closing quote, honouring escapes.
        var end = found.upperBound
        var escaped = false
        while end < data.endIndex {
            let byte = data[end]
            if escaped { escaped = false } else if byte == UInt8(ascii: "\\") { escaped = true } else if byte == UInt8(ascii: "\"") { break }
            end += 1
        }
        let literal = "\"" + String(decoding: data[found.upperBound..<end], as: UTF8.self) + "\""
        return (try? JSONDecoder().decode(String.self, from: Data(literal.utf8))) ?? nil
    }
}
