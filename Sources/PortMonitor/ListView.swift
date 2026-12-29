import AppKit
import SwiftUI

struct ListView: View {
    @Bindable var store: Store
    @State private var contentHeight: CGFloat = 0
    @FocusState private var searchFocused: Bool

    // The menu bar panel gives a ScrollView only its minimum height, so size it to the measured rows.
    private var listHeight: CGFloat {
        let cap = (NSScreen.main?.visibleFrame.height ?? 800) - 140
        return min(max(contentHeight, 60), cap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(store.freed) { FreedRow(freed: $0, store: store) }
                    if store.visibleDev.isEmpty && store.freed.isEmpty {
                        Text(store.lastScan == nil ? "Scanning…"
                             : store.query.isEmpty ? "No dev servers listening" : "No dev servers match “\(store.query)”")
                            .foregroundStyle(.secondary)
                            .padding(12)
                    }
                    ForEach(store.visibleDev) { listener in
                        DevRow(listener: listener, store: store)
                        Divider().padding(.leading, 12)
                    }
                    if !store.visibleParked.isEmpty { parkedSection }
                    if !store.visibleOther.isEmpty { otherSection }
                }
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
                })
            }
            .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }
            .frame(height: listHeight)
            Divider()
            footer
        }
        .frame(width: 460)
        .background(WindowWatcher { store.isOpen = $0 })
        .background(
            Button("") { searchFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                HStack {
                    Text("Dev servers").font(.headline)
                    Text("\(store.dev.count)").font(.headline).foregroundStyle(.secondary)
                }
                .fixedSize()
                searchField
            }
            // Column titles double as the sort control; widths match DevRow's columns.
            HStack(spacing: 8) {
                sortButton(.port)
                Spacer(minLength: 6)
                sortButton(.cpu).frame(width: 48, alignment: .trailing)
                sortButton(.memory).frame(width: 58, alignment: .trailing)
                sortButton(.age).frame(width: 58, alignment: .trailing)
            }
            .font(.callout)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func sortButton(_ key: SortKey) -> some View {
        let active = store.sort == key
        return Button {
            store.setSort(key)
        } label: {
            HStack(spacing: 2) {
                Text(key.rawValue)
                if active { Image(systemName: store.ascending ? "chevron.up" : "chevron.down").imageScale(.small) }
            }
            .fontWeight(active ? .semibold : .regular)
            .foregroundStyle(active ? .primary : .secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(String(active ? "Click to reverse" : "Sort by \(key.rawValue)"))
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            // Own placeholder: a plain TextField's prompt draws near full strength.
            TextField("", text: $store.query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { store.query = "" }
                .overlay(alignment: .leading) {
                    if store.query.isEmpty {
                        Text("Search ports, processes, projects, PIDs")
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .allowsHitTesting(false)
                    }
                }
            if store.query.isEmpty {
                Text("⌘K")
                    .font(.caption).foregroundStyle(.tertiary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))
            } else {
                Button { store.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
    }

    private var parkedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Stopped for later (\(store.visibleParked.count))")
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
            ForEach(store.visibleParked) { ParkedRow(server: $0, store: store) }
            Divider().padding(.leading, 12).padding(.top, 4)
        }
    }

    private var otherSection: some View {
        // A search opens it, so matches are not hidden behind the fold.
        DisclosureGroup(isExpanded: Binding(get: { store.showOther || !store.query.isEmpty }, set: { store.showOther = $0 })) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(store.visibleOther) { OtherRow(listener: $0) }
            }
            .padding(.top, 4)
        } label: {
            Text("Other listeners (\(store.visibleOther.count))").foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let last = store.lastScan {
                Text("Updated \(last.formatted(date: .omitted, time: .standard))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh now")
            Spacer()
            Toggle("Open at login", isOn: Binding(get: { store.loginEnabled }, set: { store.setLogin($0) }))
                .toggleStyle(.checkbox)
                .font(.caption)
            Button("Quit") { NSApp.terminate(nil) }
                .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

struct DevRow: View {
    let listener: Listener
    let store: Store

    var body: some View {
        let l = listener
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(verbatim: ":\(l.port)")
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                TechIcon(tech: l.tech)
                Text(l.name).lineLimit(1).truncationMode(.middle)
                if l.helperCount > 0 {
                    Text(verbatim: "+\(l.helperCount)")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                }
                Spacer(minLength: 6)
                Text(Format.cpu(l.cpu))
                    .foregroundStyle(store.isBusy(l) ? Color.orange : .secondary)
                    .frame(width: 48, alignment: .trailing)
                Text(Format.memory(l.rssKB))
                    .foregroundStyle(.secondary)
                    .frame(width: 58, alignment: .trailing)
                Text(Format.age(l.elapsed))
                    .foregroundStyle(store.isOld(l) ? Color.orange : .secondary)
                    .fontWeight(store.isOld(l) ? .semibold : .regular)
                    .frame(width: 58, alignment: .trailing)
            }
            .monospacedDigit()
            HStack(spacing: 6) {
                Text(l.place)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                Text(verbatim: "· " + Format.connections(l.connections))
                    .font(.caption).foregroundStyle(l.connections > 0 ? Color.primary : .secondary)
                    .fixedSize()
                Spacer(minLength: 6)
                actions
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .help(Format.tooltip(l))
    }

    @ViewBuilder private var actions: some View {
        let l = listener
        switch store.stopStates[l.id] {
        case .confirming(let helpers, let later):
            Text(verbatim: helpers > 0 ? "SIGTERM pid \(l.pid) + \(helpers) child\(helpers == 1 ? "" : "ren")?" : "SIGTERM pid \(l.pid)?")
                .font(.caption)
            Button("Cancel") { store.cancelStop(l) }.controlSize(.small)
            Button(later ? "Stop for later" : "Stop") { store.confirmStop(l, later: later) }
                .controlSize(.small).buttonStyle(.borderedProminent).tint(later ? .accentColor : .red)
        case .stopping:
            ProgressView().controlSize(.mini)
            Text("Stopping…").font(.caption).foregroundStyle(.secondary)
        case .stillRunning:
            Text("Still listening after SIGTERM").font(.caption).foregroundStyle(.orange)
            Button("Retry") { store.requestStop(l, later: false) }.controlSize(.small)
        case .failed(let message):
            Text("Stop failed: \(message)").font(.caption).foregroundStyle(.red).lineLimit(1)
        case nil:
            Button {
                NSWorkspace.shared.open(URL(string: "http://localhost:\(l.port)")!)
            } label: {
                Image(systemName: "safari")
            }
            .buttonStyle(.borderless).help(String("Open http://localhost:\(l.port)"))
            Button {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: l.cwd)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless).help(String("Reveal \(l.cwd) in Finder"))
            Button("Later") { store.requestStop(l, later: true) }
                .controlSize(.small)
                .help("Stop now and keep it under Stopped for later, to start again with the same command")
            Button("Stop") { store.requestStop(l, later: false) }.controlSize(.small)
        }
    }
}

struct ParkedRow: View {
    let server: StoppedServer
    let store: Store

    var body: some View {
        let s = server
        HStack(spacing: 8) {
            Text(verbatim: ":\(s.port)").font(.system(.body, design: .monospaced).weight(.semibold))
            TechIcon(tech: s.tech).opacity(0.6)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.name).lineLimit(1).truncationMode(.middle)
                Text("\(s.place) · stopped \(Format.age(-s.stoppedAt.timeIntervalSinceNow)) ago")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 6)
            switch store.startStates[s.id] {
            case .starting:
                ProgressView().controlSize(.mini)
                Text("Starting…").font(.caption).foregroundStyle(.secondary)
            case .failed(let message):
                Text(message).font(.caption).foregroundStyle(.red).lineLimit(1)
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: s.logPath))
                } label: {
                    Image(systemName: "doc.text")
                }
                .buttonStyle(.borderless).help(String("Open \(s.logPath)"))
                Button("Retry") { store.start(s) }.controlSize(.small)
            case nil:
                Button("Start") { store.start(s) }
                    .controlSize(.small).buttonStyle(.borderedProminent)
            }
            Button { store.forget(s) } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Forget")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .help(String("\(s.command)\n\ncwd: \(s.cwd)\nlog: \(s.logPath)"))
    }
}

struct FreedRow: View {
    let freed: FreedPort
    let store: Store

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text(verbatim: ":\(freed.port)").font(.system(.body, design: .monospaced).weight(.semibold))
            Text("freed").foregroundStyle(.green)
            Text("\(freed.name) · \(freed.place)")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button { store.dismissFreed(freed) } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.green.opacity(0.08))
    }
}

struct OtherRow: View {
    let listener: Listener

    var body: some View {
        let l = listener
        HStack(spacing: 8) {
            Text(verbatim: ":\(l.port)").font(.system(.caption, design: .monospaced))
                .frame(width: 52, alignment: .leading)
            Group {
                if l.tech.slug != nil {
                    TechIcon(tech: l.tech, size: 13)
                } else {
                    Image(nsImage: AppIcon.image(for: l.executable)).resizable().frame(width: 15, height: 15)
                }
            }
            .frame(width: 15)
            Text(l.name).font(.caption).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Group {
                Text(Format.cpu(l.cpu)).frame(width: 48, alignment: .trailing)
                Text(Format.memory(l.rssKB)).frame(width: 58, alignment: .trailing)
                Text(Format.age(l.elapsed)).frame(width: 58, alignment: .trailing)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .help(Format.tooltip(l))
    }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

enum Format {
    static func connections(_ n: Int) -> String {
        n == 0 ? "no connections" : n == 1 ? "1 connection" : "\(n) connections"
    }

    static func tooltip(_ l: Listener) -> String {
        var lines = [l.command, "", "cwd: \(l.cwd)", "\(l.address):\(l.port) · \(connections(l.connections))"]
        if !l.clients.isEmpty {
            let who = l.clients.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value))" }.joined(separator: ", ")
            lines.append("from \(who)")
        }
        lines.append("")
        for (i, p) in l.processes.enumerated() {
            lines.append("\(i == 0 ? "" : "  ↳ ")\(p.name)  pid \(p.pid)  \(cpu(p.cpu))  \(memory(p.rssKB))")
        }
        return lines.joined(separator: "\n")
    }

    static func cpu(_ v: Double) -> String { String(format: "%.1f%%", v) }

    static func memory(_ kb: Int) -> String {
        kb >= 1024 * 1024 ? String(format: "%.1f GB", Double(kb) / 1024 / 1024) : "\(kb / 1024) MB"
    }

    static func age(_ t: TimeInterval) -> String {
        let s = Int(t)
        let d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }
}

/// Reports whether the panel's window is shown, so refresh can run faster while it is open.
struct WindowWatcher: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> NSView { Watcher(onChange: onChange) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Watcher: NSView {
        let onChange: (Bool) -> Void
        private var tokens: [NSObjectProtocol] = []

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let window else { return }
            let center = NotificationCenter.default
            tokens.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                self?.onChange(true)
            })
            tokens.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                self?.onChange(false)
            })
            onChange(window.isKeyWindow || window.isVisible)
        }
    }
}
