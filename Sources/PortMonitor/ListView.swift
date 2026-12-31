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
    @FocusState private var searchFocused: Bool

    private static let panelWidth: CGFloat = 520
    // The menu bar panel gives a ScrollView only its minimum height, so size it to the measured rows.
    private var listHeight: CGFloat {
        let cap = (NSScreen.main?.visibleFrame.height ?? 800) - 180
        return min(max(store.contentHeight, 60), cap)
    }

    /// A scroller that takes width from the rows (mouse attached, or "always show scroll bars") narrows them;
    /// the column titles step in by what the rows lost, measured rather than guessed from the scroller style.
    private var scrollerInset: CGFloat {
        store.contentWidth > 0 ? max(0, Self.panelWidth - store.contentWidth) : 0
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
                    let later = store.visibleParked
                    if !later.isEmpty {
                        // One entry stays open; from two on, the section folds.
                        if later.count >= 2 {
                            SectionHeader(title: "Later", count: later.count, collapsed: store.laterCollapsed) {
                                store.laterCollapsed.toggle()
                            }
                        } else {
                            SectionHeader(title: "Later", count: later.count)
                        }
                        if later.count < 2 || !store.laterCollapsed {
                            ForEach(later) { ParkedRow(server: $0, store: store) }
                        }
                    }
                    let others = store.otherInAll
                    if !others.isEmpty {
                        // A search opens it, so matches are not hidden behind the fold.
                        let open = store.showOtherInAll || !store.query.isEmpty
                        SectionHeader(title: "Other", count: others.count, collapsed: !open) {
                            store.showOtherInAll.toggle()
                        }
                        if open {
                            ForEach(others) { OtherRow(listener: $0, store: store) }
                        }
                    }
                }
                .padding(.vertical, 4)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: ContentSizeKey.self, value: proxy.size)
                })
            }
            .onPreferenceChange(ContentSizeKey.self) { size in
                store.contentHeight = size.height
                store.contentWidth = size.width
            }
            .frame(height: listHeight)
            Divider()
            footer
        }
        .frame(width: Self.panelWidth)
        // The panel's own height, measured here: the menu bar window reports a zero fitting size.
        .background(GeometryReader { proxy in
            Color.clear.preference(key: PanelHeightKey.self, value: proxy.size.height)
        })
        .onPreferenceChange(PanelHeightKey.self) { height in
            store.panelHeight = height
            // In the same update as the new layout, so a shrinking panel is not drawn once before its window follows.
            WindowWatcher.Watcher.current?.fitWindow(to: height)
        }
        // Top-aligned in a window still at its old size, so the resize that follows only trims the bottom
        // instead of the rows first showing centred and then jumping up.
        .frame(maxHeight: .infinity, alignment: .top)
        .background(WindowWatcher(panelHeight: store.panelHeight) { store.isOpen = $0 })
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
                if #available(macOS 14.2, *), store.muteAll || !store.audible.isEmpty { muteAllButton }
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
            .padding(.trailing, scrollerInset)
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

    /// Shaped like the search field beside it; the count is the dev servers playing sound.
    private var muteAllButton: some View {
        let on = store.muteAll
        let hovering = store.hoveredControl == "mute-all"
        return Button { store.muteAll.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: on ? "speaker.slash.fill" : "speaker.wave.2.fill")
                if hovering { Text(on ? "Unmute all" : "Mute all") }
                if !store.audible.isEmpty { Text(verbatim: "\(store.audible.count)").monospacedDigit() }
            }
            .foregroundStyle(on ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.primary))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.orange.opacity(0.15) : Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { store.hover(control: "mute-all", $0) }
        .help(on ? "Muting every dev server that plays sound, including ones that start later"
                 : "Mute every dev server that plays sound, including ones that start later")
        .accessibilityLabel(on ? "Unmute all" : "Mute all")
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
    private var hovering: Bool { store.hoveredRow == listener.id }
    private var expanded: Bool { store.expanded.contains(listener.id) }

    var body: some View {
        let l = listener
        VStack(alignment: .leading, spacing: 2) {
            summary
                .contentShape(Rectangle())
                .onTapGesture { store.toggleExpanded(l.id) }
            if case .confirming = store.stopStates[l.id], let hint = restartHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .padding(.leading, Column.detailIndent)
            }
            if let error = store.muteErrors[l.id] {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .padding(.leading, Column.detailIndent)
            }
            if expanded {
                DetailsView(listener: l, store: store)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(hovering || expanded ? Color.primary.opacity(0.05) : .clear)
        .onHover { store.hover(row: l.id, $0) }
    }

    /// An agent that started a server tends to notice it gone and start it again.
    private var restartHint: String? {
        guard let origin = listener.origin, let agent = origin.agent else { return nil }
        let who = origin.title.map { "\(agent) “\($0)”" } ?? "\(agent) (pid \(origin.pid))"
        return "Started by \(who); it may start it again."
    }

    // Details open on click rather than as a tooltip: a tooltip lingers and covers the next row's buttons.
    @ViewBuilder private var summary: some View {
        let l = listener
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Column.spacing) {
                Text(verbatim: "\(l.port)")
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .frame(width: Column.port, alignment: .leading)
                TechIcon(tech: l.tech, size: Column.icon)
                Text(l.name).lineLimit(1).truncationMode(.middle)
                if l.helperCount > 0 {
                    Text(verbatim: "+\(l.helperCount)")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                }
                if hovering || expanded {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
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
                    if store.stopStates[l.id] == nil { ActionButtonsReserve(mute: showsMute).hidden() }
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

    private var showsMute: Bool { store.audible.contains(listener.id) || store.isMuted(listener) }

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
            if showsMute {
                let muted = store.isMuted(l)
                ActionButton(title: muted ? "Unmute" : "Mute", symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                             id: "\(l.id)/mute", store: store) { store.toggleMute(l) }
                    .tint(muted ? .orange : nil)
            }
            ActionButton(title: "Open", symbol: "safari", id: "\(l.id)/open", store: store) {
                NSWorkspace.shared.open(URL(string: "http://localhost:\(l.port)")!)
            }
            ActionButton(title: "Finder", symbol: "folder", id: "\(l.id)/finder", store: store) {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: l.cwd)
            }
            ActionButton(title: "Later", symbol: "pause.circle", id: "\(l.id)/later", store: store) { store.requestStop(l, later: true) }
            ActionButton(title: "Stop", symbol: "stop.circle", id: "\(l.id)/stop", store: store) { store.requestStop(l, later: false) }
                .tint(.red)
        }
    }
}

/// A details line that acts on click; on hover it highlights and names its action at the right.
/// The hint floats over room reserved at text height (`widestHint`), so showing it changes neither
/// the line's wrapping nor its height (an SF Symbol is taller than caption text).
struct ClickableLine<Content: View>: View {
    let hint: String
    let hintSymbol: String
    var widestHint: String? = nil
    let id: String
    let store: Store
    let action: () -> Void
    @ViewBuilder let content: Content
    private var hovering: Bool { store.hoveredControl == id }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                content.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    Color.clear.frame(width: 14, height: 1)
                    Text(widestHint ?? hint)
                }
                .hidden()
                .fixedSize()
                .overlay(alignment: .trailing) {
                    if hovering {
                        HStack(spacing: 4) {
                            Image(systemName: hintSymbol).imageScale(.small)
                            Text(hint)
                        }
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(hovering ? Color.primary.opacity(0.07) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -4)
        .onHover { inside in
            store.hover(control: id, inside)
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        // Collapsing the row under the pointer sends no exit, which would leave the hand cursor stuck.
        .onDisappear {
            if hovering {
                NSCursor.pop()
                store.hover(control: id, false)
            }
        }
    }
}

/// A row button shown as its icon; it spells out its name while the pointer is on it.
struct ActionButton: View {
    let title: String
    let symbol: String
    let id: String
    let store: Store
    let action: () -> Void
    private var hovering: Bool { store.hoveredControl == id }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                if hovering { Text(title) }
            }
        }
        .onHover { store.hover(control: id, $0) }
        .accessibilityLabel(title)
    }
}

/// The row's buttons with the longest name spelled out; only used for its size.
struct ActionButtonsReserve: View {
    var mute = false

    var body: some View {
        HStack(spacing: 6) {
            if mute { Button {} label: { Image(systemName: "speaker.slash.fill") } }
            Button {} label: { Image(systemName: "safari") }
            Button {} label: { HStack(spacing: 4) { Image(systemName: "folder"); Text(mute ? "Unmute" : "Finder") } }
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
                Text(s.command)
                    .font(.system(.caption2, design: .monospaced)).foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 6)
            // Same buttons as a dev row: icons at rest, faint until the row is hovered, named under the pointer.
            ZStack(alignment: .trailing) {
                HStack(spacing: 6) {
                    Button {} label: { HStack(spacing: 4) { Image(systemName: "play.fill"); Text("Forget") } }
                    Button {} label: { Image(systemName: "xmark") }
                }
                .hidden()
                HStack(spacing: 6) { actions }
                    .opacity(hovering || store.startStates[s.id] != nil ? 1 : 0.6)
            }
            .buttonStyle(.bordered).controlSize(.small)
            .fixedSize()
            .layoutPriority(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .onHover { store.hover(row: rowID, $0) }
    }

    private var rowID: String { "later/\(server.id)" }
    private var hovering: Bool { store.hoveredRow == rowID }

    @ViewBuilder private var actions: some View {
        let s = server
        switch store.startStates[s.id] {
        case .starting:
            ProgressView().controlSize(.mini)
            Text("Starting…").font(.caption).foregroundStyle(.secondary)
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.red).lineLimit(1)
            ActionButton(title: "Log", symbol: "doc.text", id: "\(rowID)/log", store: store) {
                NSWorkspace.shared.open(URL(fileURLWithPath: s.logPath))
            }
            ActionButton(title: "Retry", symbol: "arrow.clockwise", id: "\(rowID)/retry", store: store) { store.start(s) }
        case nil:
            ActionButton(title: "Start", symbol: "play.fill", id: "\(rowID)/start", store: store) { store.start(s) }
        }
        ActionButton(title: "Forget", symbol: "xmark", id: "\(rowID)/forget", store: store) { store.forget(s) }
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
    private var hovering: Bool { store.hoveredRow == listener.id }
    private var expanded: Bool { store.expanded.contains(listener.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
                .contentShape(Rectangle())
                .onTapGesture { store.toggleExpanded(listener.id) }
            if expanded {
                DetailsView(listener: listener, store: store)
                    .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
        .background(hovering || expanded ? Color.primary.opacity(0.05) : .clear)
        .onHover { store.hover(row: listener.id, $0) }
    }

    private var summary: some View {
        let l = listener
        return HStack(spacing: Column.spacing) {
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
    }
}

/// Shown when a row is clicked: the finer version of what the row already says (full command and path,
/// start time, bind address and peers, per-process split), never the same values again.
struct DetailsView: View {
    let listener: Listener
    let store: Store
    private var copied: Bool { store.copiedCommand == listener.id }

    var body: some View {
        let l = listener
        VStack(alignment: .leading, spacing: 5) {
            ClickableLine(hint: copied ? "Copied" : "Copy", hintSymbol: copied ? "checkmark" : "doc.on.doc", widestHint: "Copied",
                          id: "\(l.id)/command", store: store) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(l.command, forType: .string)
                store.copiedCommand = l.id
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if store.copiedCommand == l.id { store.copiedCommand = nil }
                }
            } content: {
                Text(l.command)
                    .font(.system(.caption, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ClickableLine(hint: "Show in Finder", hintSymbol: "arrow.up.forward.app", id: "\(l.id)/folder", store: store) {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: l.cwd)
            } content: {
                detail("folder", l.cwd)
            }
            detail("clock", "Started " + Date(timeIntervalSinceNow: -l.elapsed).formatted(date: .abbreviated, time: .shortened))
            detail("network", binding + (l.peers.isEmpty ? " · no connections" : ""))
            ForEach(l.peers, id: \.self) { PeerLine(peer: $0) }
                .padding(.leading, 18)
            if let origin = l.origin {
                detail(origin.agent != nil ? "sparkles" : "arrow.turn.left.up", Format.origin(origin))
            }
            if l.helperCount == 0 {
                detail("number", "pid \(l.pid)")
            } else {
                ForEach(Array(l.processes.enumerated()), id: \.element.pid) { i, p in
                    HStack(spacing: 6) {
                        Image(systemName: i == 0 ? "cpu" : "arrow.turn.down.right")
                            .foregroundStyle(.tertiary).frame(width: 12)
                        Text(verbatim: p.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(verbatim: "pid \(p.pid)")
                        Text(Format.cpu(p.cpu)).frame(width: Column.cpu, alignment: .trailing)
                        Text(Format.memory(p.rssKB)).frame(width: Column.memory, alignment: .trailing)
                    }
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
    }

    private var binding: String {
        switch listener.address {
        case "*", "0.0.0.0", "[::]": return "Bound to all interfaces, reachable from your network"
        case "127.0.0.1", "[::1]", "localhost": return "Bound to \(listener.address), this Mac only"
        default: return "Bound to \(listener.address)"
        }
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.tertiary).frame(width: 12)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One connection in the details: the client app and pid on this Mac, or the other device's address.
struct PeerLine: View {
    let peer: Peer

    var body: some View {
        HStack(spacing: 6) {
            if peer.app != nil {
                Image(nsImage: AppIcon.image(for: peer.executable)).resizable().frame(width: 12, height: 12)
            } else {
                Image(systemName: peer.isLocal ? "desktopcomputer" : "wifi")
                    .foregroundStyle(peer.isLocal ? Color.secondary : Color.orange)
                    .frame(width: 12)
            }
            Text(peer.app ?? (peer.isLocal ? "This Mac" : "Another device"))
                .foregroundStyle(.secondary).lineLimit(1)
            if let pid = peer.pid {
                Text(verbatim: "pid \(pid)").foregroundStyle(.tertiary)
            }
            Spacer(minLength: 6)
            Text(verbatim: "\(peer.host):\(peer.port)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(peer.isLocal ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.orange))
        }
        .monospacedDigit()
    }
}

private struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct ContentSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        value = CGSize(width: max(value.width, next.width), height: max(value.height, next.height))
    }
}

enum Format {
    static func origin(_ o: Origin) -> String {
        if o.orphaned { return "Started by a process that has since exited" }
        if let agent = o.agent {
            return (["Started by \(agent)", o.title.map { "“\($0)”" }, o.place.isEmpty ? nil : o.place, "pid \(o.pid)"] as [String?])
                .compactMap { $0 }.joined(separator: " · ")
        }
        return "Started by \(o.command) · pid \(o.pid)"
    }

    static func connections(_ n: Int) -> String {
        n == 0 ? "no connections" : n == 1 ? "1 connection" : "\(n) connections"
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
    /// The panel's measured height.
    let panelHeight: CGFloat
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> NSView { Watcher(onChange: onChange) }

    // The menu bar panel grows with its content but never shrinks back, leaving fewer rows centred in a tall
    // window; fit the window to the panel after each layout.
    func updateNSView(_ nsView: NSView, context: Context) {
        let height = panelHeight
        DispatchQueue.main.async { (nsView as? Watcher)?.fitWindow(to: height) }
    }

    final class Watcher: NSView {
        /// The panel's watcher; there is one panel.
        static weak var current: Watcher?

        let onChange: (Bool) -> Void
        private var tokens: [NSObjectProtocol] = []
        /// The panel's top edge (under the menu bar) while it is open; fitWindow keeps it there.
        private var pinnedTop: CGFloat?

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
            Watcher.current = self
        }

        required init?(coder: NSCoder) { fatalError() }

        /// Sizes the window to the panel, keeping the top edge where it is (under the menu bar).
        func fitWindow(to height: CGFloat) {
            guard let window, height > 0, window.isVisible, abs(window.frame.height - height) > 0.5 else { return }
            let top = pinnedTop ?? window.frame.maxY
            // Hold the screen until the resized window and its new content are drawn together.
            window.disableScreenUpdatesUntilFlush()
            window.setFrame(NSRect(x: window.frame.minX, y: top - height, width: window.frame.width, height: height),
                            display: true, animate: false)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let window else { return }
            let center = NotificationCenter.default
            // Open while the panel is key or on screen, whichever the system reports first.
            let update: (Notification) -> Void = { [weak self, weak window] _ in
                guard let self, let window else { return }
                let open = window.isKeyWindow || window.occlusionState.contains(.visible)
                if open, self.pinnedTop == nil { self.pinnedTop = window.frame.maxY }
                if !open { self.pinnedTop = nil }
                self.onChange(open)
            }
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didChangeOcclusionStateNotification] {
                tokens.append(center.addObserver(forName: name, object: window, queue: .main, using: update))
            }
            update(Notification(name: NSWindow.didBecomeKeyNotification))
        }
    }
}
