import AppKit
import SwiftUI

enum ListenerGroup: String, CaseIterable, Identifiable {
    case devServers = "Dev servers", services = "Services", databases = "Databases", browsers = "Browsers"
    var id: Self { self }
}

/// What a listener is built with: its logo (a Simple Icons file in Resources/Icons) and the group it is listed under.
struct Tech: Hashable {
    let slug: String?
    let hex: String?
    let symbol: String
    let group: ListenerGroup

    static let unknown = Tech(slug: nil, hex: nil, symbol: "server.rack", group: .services)

    private static func brand(_ slug: String, _ hex: String, _ group: ListenerGroup) -> Tech {
        Tech(slug: slug, hex: hex, symbol: "server.rack", group: group)
    }

    // Colours from Simple Icons 16.42.0.
    static let next = brand("nextdotjs", "000000", .devServers)
    static let vite = brand("vite", "9135FF", .devServers)
    static let nuxt = brand("nuxt", "00DC82", .devServers)
    static let astro = brand("astro", "BC52EE", .devServers)
    static let node = brand("nodedotjs", "5FA04E", .devServers)
    static let bun = brand("bun", "000000", .devServers)
    static let deno = brand("deno", "000000", .devServers)
    static let python = brand("python", "3776AB", .devServers)
    static let ruby = brand("ruby", "CC342D", .devServers)
    static let php = brand("php", "777BB4", .devServers)
    static let go = brand("go", "00ADD8", .services)
    static let rust = brand("rust", "000000", .services)
    static let nginx = brand("nginx", "009639", .services)
    static let docker = brand("docker", "6172FF", .services)
    static let postgres = brand("postgresql", "4169E1", .databases)
    static let mysql = brand("mysql", "4479A1", .databases)
    static let mariadb = brand("mariadb", "003545", .databases)
    static let redis = brand("redis", "FF4438", .databases)
    static let mongodb = brand("mongodb", "47A248", .databases)
    static let chrome = brand("googlechrome", "4285F4", .browsers)

    /// `sniff` also looks inside a compiled binary for Go or Rust markers.
    static func detect(executable: String, command: String, sniff: Bool) -> Tech {
        // A process whose binary was since deleted (e.g. node upgraded by Homebrew) has no executable path; argv[0] still names it.
        let path = executable.isEmpty ? String(command.split(separator: " ").first ?? "") : executable
        let base = (path as NSString).lastPathComponent.lowercased()
        if command.contains("--headless") || command.contains("--remote-debugging-port") { return .chrome }
        switch base {
        case "postgres", "postmaster": return .postgres
        case "mysqld": return .mysql
        case "mariadbd": return .mariadb
        case "redis-server", "valkey-server": return .redis
        case "mongod", "mongos": return .mongodb
        case "nginx": return .nginx
        default: break
        }
        if base.hasPrefix("com.docker") || base == "docker" { return .docker }

        let words = command.split(separator: " ").map { ($0 as NSString).lastPathComponent.lowercased() }
        if words.contains("next") || words.contains("next-server") { return .next }
        if words.contains("nuxt") || words.contains("nuxi") { return .nuxt }
        if words.contains("astro") { return .astro }
        if words.contains("vite") { return .vite }

        if base.hasPrefix("node") { return .node }
        if base == "bun" { return .bun }
        if base == "deno" { return .deno }
        if base.hasPrefix("python") { return .python }
        if base.hasPrefix("ruby") { return .ruby }
        if base.hasPrefix("php") { return .php }
        if sniff, let built = BinarySniffer.language(of: executable) { return built }
        return .unknown
    }

    var color: Color {
        guard let hex, let value = UInt32(hex, radix: 16) else { return .secondary }
        let r = Double(value >> 16 & 0xFF) / 255, g = Double(value >> 8 & 0xFF) / 255, b = Double(value & 0xFF) / 255
        // Black and near-black logos would vanish in dark mode.
        if 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.15 { return .primary }
        return Color(red: r, green: g, blue: b)
    }
}

/// Go and Rust leave recognisable strings in their binaries; results are cached per path.
enum BinarySniffer {
    private static let lock = NSLock()
    private static var cache: [String: Tech?] = [:]
    private static let goMarker = Data([0xFF]) + Data(" Go buildinf:".utf8)
    private static let rustMarker = Data("/rustc/".utf8)

    static func language(of path: String) -> Tech? {
        guard !path.isEmpty else { return nil }
        lock.lock()
        if let hit = cache[path] { lock.unlock(); return hit }
        lock.unlock()
        var found: Tech?
        if let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) {
            if data.range(of: goMarker) != nil {
                found = .go
            } else if data.range(of: rustMarker) != nil {
                found = .rust
            }
        }
        lock.lock()
        cache[path] = found
        lock.unlock()
        return found
    }
}

enum IconCache {
    private static var images: [String: NSImage] = [:]

    static func image(_ slug: String) -> NSImage? {
        if let image = images[slug] { return image }
        guard let url = Bundle.main.url(forResource: slug, withExtension: "svg", subdirectory: "Icons"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        images[slug] = image
        return image
    }
}

/// Finder's icon for the app an executable belongs to (its outermost .app), or for the executable itself.
enum AppIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(for executable: String) -> NSImage {
        var path = executable
        if let range = executable.range(of: ".app/") {
            path = String(executable[..<range.lowerBound]) + ".app"
        }
        if let image = cache[path] { return image }
        let image = NSWorkspace.shared.icon(forFile: path.isEmpty ? "/bin/sh" : path)
        cache[path] = image
        return image
    }
}

struct TechIcon: View {
    let tech: Tech
    var size: CGFloat = 15

    var body: some View {
        Group {
            if let slug = tech.slug, let image = IconCache.image(slug) {
                Image(nsImage: image).resizable().renderingMode(.template).foregroundStyle(tech.color)
            } else {
                Image(systemName: tech.symbol).resizable().foregroundStyle(.secondary)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: size, height: size)
    }
}
