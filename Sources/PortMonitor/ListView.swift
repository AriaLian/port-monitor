import AppKit
import SwiftUI

/// Shared column widths, so the sort header lines up with every row.
enum Column {
    static let port: CGFloat = 52
    static let icon: CGFloat = 15
    static let cpu: CGFloat = 50
    static let memory: CGFloat = 62
    static let age: CGFloat = 58
    static let spacing: CGFloat = 8
    /// Where a row's second line starts: under its name.
    static let detailIndent = port + spacing + icon + spacing
}

struct ListView: View {
    @Bindable var store: Store
    @State private var contentHeight: CGFloat = 0
    @FocusState private var searchFocused: Bool

    // The menu bar panel gives a ScrollView only its minimum height, so size it to the measured rows.
    private var listHeight: CGFloat {
        let cap = (NSScreen.main?.visibleFrame.height ?? 800) - 180
        return min(max(contentHeight, 60), cap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(store.freed) { FreedRow(freed: $0, store: store) }
                    emptyState
                    ForEach(store.visibleRows) { listener in
                        if listener.isDev {
                            DevRow(listener: listener, store: store)
                        } else {
                            OtherRow(listener: listener, store: store)
                        }
                    }
                    if !store.visibleParked.isEmpty {
                        SectionHeader(title: "Stopped for later", count: store.visibleParked.count)
                        ForEach(store.visibleParked) { ParkedRow(server: $0, store: store) }
                    }
                    let others = store.otherInAll
                    if !others.isEmpty {
                        // A search opens it, so matches are not hidden behind the fold.
                        let open = store.showOtherInAll || !store.query.isEmpty
                        SectionHeader(title: "Other listeners", count: others.count, collapsed: !open) {
                            store.showOtherInAll.toggle()
                        }
                        if open {
                            ForEach(others) { OtherRow(listener: $0, store: store) }
                        }
                    }
                }
                .padding(.vertical, 4)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
                })
            }
            .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }
            .frame(height: listHeight)
            Divider()
            footer
        }
        .frame(width: 520)
        .background(WindowWatcher { store.isOpen = $0 })
        .background(
            Button("") { searchFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
        )
    }

    @ViewBuilder private var emptyState: some View {
        if store.visibleRows.isEmpty && store.visibleParked.isEmpty && store.freed.isEmpty
            && !(!store.query.isEmpty && !store.otherInAll.isEmpty) {
            Text(store.lastScan == nil ? "Scanning…"
                 : !store.query.isEmpty ? "Nothing matches “\(store.query)”"
                 : store.filter == .all ? "No dev servers listening" : "Nothing here")
                .foregroundStyle(.secondary)
                .padding(12)
        }
    }

    // Scrolls sideways only when every filter shows with two-digit counts and they no longer fit.
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) { filterChips }
    }

    private var filterChips: some View {
        HStack(spacing: 6) {
            ForEach(store.filters, id: \.filter) { item in
                let selected = store.filter == item.filter
                Button {
                    store.filter = item.filter
                } label: {
                    HStack(spacing: 4) {
                        Text(item.filter.title)
                        Text(verbatim: "\(item.count)").foregroundStyle(selected ? Color.white.opacity(0.8) : .secondary)
                    }
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : .primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(0.07)))
                    .contentShape(Capsule())
                    .fixedSize()
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Port Monitor").font(.headline).fixedSize()
                searchField
            }
            filterBar
            HStack(spacing: Column.spacing) {
                sortButton(.port)
                Spacer(minLength: 6)
                sortButton(.cpu).frame(width: Column.cpu, alignment: .trailing)
                sortButton(.memory).frame(width: Column.memory, alignment: .trailing)
                sortButton(.age).frame(width: Column.age, alignment: .trailing)
            }
            .font(.callout)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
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

struct SectionHeader: View {
    let title: String
    let count: Int
    var collapsed: Bool? = nil
    var toggle: (() -> Void)? = nil

    var body: some View {
        Group {
            if let toggle {
                Button(action: toggle) { label }.buttonStyle(.plain)
            } else {
                label
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private var label: some View {
        HStack(spacing: 5) {
            if let collapsed {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 10)
            }
            Text(title.uppercased()).font(.caption.weight(.semibold)).kerning(0.4)
            Text(verbatim: "· \(count)").font(.caption)
            Spacer()
        }
        .foregroundStyle(.secondary)
        .contentShape(Rectangle())
    }
}

struct DevRow: View {
    let listener: Listener
    let store: Store
    @State private var hovering = false

    var body: some View {
        summary
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(hovering ? Color.primary.opacity(0.05) : .clear)
            .onHover { hovering = $0 }
    }

    @ViewBuilder private var summary: some View {
        let l = listener
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Column.spacing) {
                Text(verbatim: "\(l.port)")
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .frame(width: Column.port, alignment: .leading)
                TechIcon(tech: l.tech, size: Column.icon)
                // The details tooltip sits on the text only, so it never covers the buttons.
                Text(l.name).lineLimit(1).truncationMode(.middle)
                    .help(Format.tooltip(l))
                if l.helperCount > 0 {
                    Text(verbatim: "+\(l.helperCount)")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                }
                Spacer(minLength: 6)
                Text(Format.cpu(l.cpu))
                    .foregroundStyle(store.isBusy(l) ? Color.orange : .secondary)
                    .frame(width: Column.cpu, alignment: .trailing)
                Text(Format.memory(l.rssKB))
                    .foregroundStyle(.secondary)
                    .frame(width: Column.memory, alignment: .trailing)
                Text(Format.age(l.elapsed))
                    .foregroundStyle(store.isOld(l) ? Color.orange : .secondary)
                    .fontWeight(store.isOld(l) ? .semibold : .regular)
                    .frame(width: Column.age, alignment: .trailing)
            }
            .monospacedDigit()
            HStack(spacing: 6) {
                Text(l.place)
                    .foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(Format.tooltip(l))
                HStack(spacing: 2) {
                    Image(systemName: "link")
                    Text(verbatim: "\(l.connections)").monospacedDigit()
                }
                .foregroundStyle(l.connections > 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .fixedSize()
                .help(Format.connections(l.connections))
                .accessibilityLabel(Format.connections(l.connections))
                Spacer(minLength: 6)
                // The hidden copy reserves room for the widest button name, so the project name
                // keeps its width when a button spells out its name.
                ZStack(alignment: .trailing) {
                    if store.stopStates[l.id] == nil { ActionButtonsReserve().hidden() }
                    HStack(spacing: 6) { actions }
                        .opacity(hovering || store.stopStates[l.id] != nil ? 1 : 0.6)
                }
                .buttonStyle(.bordered).controlSize(.small)
                .fixedSize()
                .layoutPriority(1)
            }
            .font(.caption)
            .frame(minHeight: 22)
            .padding(.leading, Column.detailIndent)
        }
    }

    @ViewBuilder private var actions: some View {
        let l = listener
        switch store.stopStates[l.id] {
        case .confirming(let helpers, let later):
            Text(verbatim: helpers > 0 ? "SIGTERM pid \(l.pid) + \(helpers) child\(helpers == 1 ? "" : "ren")?" : "SIGTERM pid \(l.pid)?")
            Button("Cancel") { store.cancelStop(l) }.controlSize(.small)
            Button(later ? "Stop for later" : "Stop") { store.confirmStop(l, later: later) }
                .controlSize(.small).buttonStyle(.borderedProminent).tint(later ? .accentColor : .red)
        case .stopping:
            ProgressView().controlSize(.mini)
            Text("Stopping…").foregroundStyle(.secondary)
        case .stillRunning:
            Text("Still listening after SIGTERM").foregroundStyle(.orange)
            Button("Retry") { store.requestStop(l, later: false) }.controlSize(.small)
        case .failed(let message):
            Text("Stop failed: \(message)").foregroundStyle(.red).lineLimit(1)
        case nil:
            ActionButton(title: "Open", symbol: "safari") {
                NSWorkspace.shared.open(URL(string: "http://localhost:\(l.port)")!)
            }
            ActionButton(title: "Finder", symbol: "folder") {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: l.cwd)
            }
            ActionButton(title: "Later", symbol: "pause.circle") { store.requestStop(l, later: true) }
            ActionButton(title: "Stop", symbol: "stop.circle") { store.requestStop(l, later: false) }
                .tint(.red)
        }
    }
}

/// A row button shown as its icon; it spells out its name while the pointer is on it.
struct ActionButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                if hovering { Text(title) }
            }
        }
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
    }
}

/// The row's four buttons with the longest name ("Finder") spelled out; only used for its size.
struct ActionButtonsReserve: View {
    var body: some View {
        HStack(spacing: 6) {
            Button {} label: { Image(systemName: "safari") }
            Button {} label: { HStack(spacing: 4) { Image(systemName: "folder"); Text("Finder") } }
            Button {} label: { Image(systemName: "pause.circle") }
            Button {} label: { Image(systemName: "stop.circle") }
        }
        .accessibilityHidden(true)
    }
}

struct ParkedRow: View {
    let server: StoppedServer
    let store: Store

    var body: some View {
        let s = server
        HStack(spacing: Column.spacing) {
            Text(verbatim: "\(s.port)")
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: Column.port, alignment: .leading)
            TechIcon(tech: s.tech, size: Column.icon).opacity(0.6)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.name).lineLimit(1).truncationMode(.middle)
                Text("\(s.place) · stopped \(Format.age(-s.stoppedAt.timeIntervalSinceNow)) ago")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .help(String("\(s.command)\n\ncwd: \(s.cwd)\nlog: \(s.logPath)"))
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
                Button { store.start(s) } label: { Label("Start", systemImage: "play.fill") }
                    .controlSize(.small).buttonStyle(.borderedProminent)
            }
            Button { store.forget(s) } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Forget")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }
}

struct FreedRow: View {
    let freed: FreedPort
    let store: Store

    var body: some View {
        HStack(spacing: Column.spacing) {
            Text(verbatim: "\(freed.port)")
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .frame(width: Column.port, alignment: .leading)
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                .frame(width: Column.icon)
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
    let store: Store

    var body: some View {
        let l = listener
        HStack(spacing: Column.spacing) {
            Text(verbatim: "\(l.port)").font(.system(.caption, design: .monospaced))
                .frame(width: Column.port, alignment: .leading)
            Group {
                if l.tech.slug != nil {
                    TechIcon(tech: l.tech, size: 13)
                } else {
                    Image(nsImage: AppIcon.image(for: l.executable)).resizable().frame(width: 15, height: 15)
                }
            }
            .frame(width: Column.icon)
            Text(l.name).font(.caption).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Group {
                Text(Format.cpu(l.cpu)).frame(width: Column.cpu, alignment: .trailing)
                Text(Format.memory(l.rssKB)).frame(width: Column.memory, alignment: .trailing)
                Text(Format.age(l.elapsed)).frame(width: Column.age, alignment: .trailing)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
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
