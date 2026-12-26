import Shared
import SwiftUI

/// The TV guide: channels down the left, time across, a white line at now. A drag scrolls
/// either up/down or sideways, never both (Hayat 2026-10-31: the free 2-way pan felt like an
/// overlay); the channel column and the times stay put. Tap a programme to see its details, double-tap
/// it (or tap the channel) to watch. Opened from Home's "TV guide".
///
/// iPhone: a details card slides up over the grid. iPad: the details sit above the grid with the
/// channel playing muted on their right.
struct GuideView: View {
    @Environment(PlaylistStore.self) private var store
    @Environment(\.lumenWide) private var wide
    @State private var source: Source?
    @State private var selected: Selection?
    @State private var playing: PlayerRoute?
    @State private var position = ScrollPosition(edge: .leading)
    /// Which day is chosen. Only this is state, not the scroll position: that changes on every
    /// frame and rebuilt the whole grid each time.
    @State private var showsTomorrow = false
    @State private var schedules = GuideSchedules()
    @State private var now = Date.now
    /// The grid starts at the last half hour, so it opens on what's on now, and runs 30 hours
    /// (the guide keeps 36).
    @State private var windowStart = GuideView.halfHour(before: .now)
    /// iPad and Mac only, made when first needed (a player also takes over the device's sound).
    @State private var preview: LivePlayerModel?
    @State private var previewTask: Task<Void, Never>?

    enum Source: Hashable {
        case favourites
        case category(String)
    }

    struct Selection: Equatable {
        let channelKey: String
        let programmeStart: Int64?
    }

    // Sizes: points per minute of programme, row height, channel tile width.
    private var ppm: CGFloat { wide ? 6 : 3.4 }
    private var rowHeight: CGFloat { 64 }
    private var tileWidth: CGFloat { wide ? 96 : 80 }
    private let gap: CGFloat = 8
    private let hours: Double = 30

    var body: some View {
        Group {
            if let playlist = store.selected, case .loaded(let loaded) = store.state(of: playlist) {
                content(playlist, loaded)
            } else {
                StatusMessage(text: "Loading channels…", loading: true)
            }
        }
        .background(AmbientBackground())
        .navBar(.visible)
        .clearNavBar()
        .hideTopScrollEdgeEffect()
        .navigationTitle("TV guide")
        .inlineTitle()
        .playerCover($playing)
        .task {
            // Moves the now line (and "starts in …") along.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                now = .now
            }
        }
        .onChange(of: playing == nil) { _, closed in
            // One stream at a time: providers often allow a single connection.
            if !closed { previewTask?.cancel(); preview?.stop() }
        }
        .onDisappear { previewTask?.cancel(); preview?.stop() }
    }

    // MARK: Layout

    private func content(_ playlist: Playlist, _ loaded: LoadedLibrary) -> some View {
        let favourites = store.favourites(in: playlist)
        let current: Source? = source ?? (favourites.isEmpty ? store.visibleLiveCategories(loaded, in: playlist).first.map { Source.category($0.key) } : Source.favourites)
        let rows: [LiveChannel] = switch current {
        case .favourites: favourites
        case .category(let name): loaded.channelsByCategory[name] ?? []
        case nil: []
        }
        let guide = store.guide(for: playlist)
        return VStack(alignment: .leading, spacing: 0) {
            if wide {
                panel(rows: rows, guide: guide)
                    .padding(.horizontal, 48)
                    .padding(.bottom, 24)
            }
            tools(current: current, favourites: favourites, loaded: loaded)
            status(playlist)
            grid(rows: rows, guide: guide)
                // Part of the layout, above the tab bar: the grid ends where the card starts.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !wide, let selection = selected, let channel = rows.first(where: { $0.key == selection.channelKey }) {
                        DetailsCard(channel: channel, programme: programme(selection, guide), now: now,
                                    watch: { play(channel, in: rows) }, close: { selected = nil })
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
        }
        .animation(.easeOut(duration: 0.2), value: selected)
        .onChange(of: selected) { _, selection in
            if wide { startPreview(selection.flatMap { s in rows.first { $0.key == s.channelKey } }) }
        }
        .onAppear {
            if wide, selected == nil, let first = rows.first {
                selected = Selection(channelKey: first.key, programmeStart: guide?.nowNext(first, at: now)?.now?.start)
            }
        }
        .toolbar {
            if !wide { ToolbarItem(placement: .lumenTrailing) { nowButton } }
        }
    }

    /// Today or Tomorrow, Now (iPhone: in the bar) and which channels.
    private func tools(current: Source?, favourites: [LiveChannel], loaded: LoadedLibrary) -> some View {
        HStack(spacing: 20) {
            Picker("Day", selection: Binding(get: { showsTomorrow }, set: { showDay(tomorrow: $0) })) {
                Text("Today").tag(false)
                Text("Tomorrow").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: wide ? 260 : 248)
            if wide { nowButton.foregroundStyle(LumenColors.accent).buttonStyle(.plain) }
            Spacer(minLength: 0)
            sourceMenu(current: current, favourites: favourites, loaded: loaded)
        }
        .font(LumenFont.body)
        .padding(.horizontal, wide ? 48 : 20)
        .padding(.top, wide ? 0 : 8)
        .padding(.bottom, 12)
    }

    private var nowButton: some View { Button("Now") { showDay(tomorrow: false) } }

    private func showDay(tomorrow: Bool) {
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(24 * 3600)
        // Tomorrow from 6 AM: nothing much is on before.
        scroll(to: tomorrow ? midnight.addingTimeInterval(6 * 3600) : now.addingTimeInterval(-15 * 60))
    }

    private func sourceMenu(current: Source?, favourites: [LiveChannel], loaded: LoadedLibrary) -> some View {
        Menu {
            Picker("Channels", selection: Binding(get: { current }, set: { source = $0; selected = nil })) {
                if !favourites.isEmpty { Text("Favourites").tag(Optional(Source.favourites)) }
                if let playlist = store.selected {
                    ForEach(store.visibleLiveCategories(loaded, in: playlist), id: \.key) { category in
                        Text(category.title).tag(Optional(Source.category(category.key)))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title(current, loaded)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
            }
            .font(LumenFont.body)
            .foregroundStyle(LumenColors.accent)
            .frame(maxWidth: 200, minHeight: 32, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .plainMenu()
    }

    /// Loading / failed / no guide, as one line above the grid.
    @ViewBuilder
    private func status(_ playlist: Playlist) -> some View {
        let line: (String, Bool)? = switch store.guideState(of: playlist) {
        case .idle, .loading: ("Loading the TV guide…", false)
        case .failed(let message): (message, true)
        case .unavailable: ("This playlist has no TV guide link.", false)
        case .loaded: nil
        }
        if let line {
            HStack(spacing: 10) {
                if !line.1 { LoadingLine(maxWidth: 60).frame(width: 60) }
                Text(line.0).font(LumenFont.caption).foregroundStyle(LumenColors.textSecondary).lineLimit(2)
                if line.1 {
                    Button("Try again") { Task { await store.loadGuide(playlist) } }
                        .font(LumenFont.caption.weight(.semibold))
                        .foregroundStyle(LumenColors.textPrimary)
                }
            }
            .padding(.horizontal, wide ? 48 : 20)
            .padding(.bottom, 10)
        }
    }

    // MARK: Grid

    /// Two nested scroll views instead of one free 2-axis one: sideways outside (the times scroll
    /// with the programmes), up/down inside (the times stay on top). iOS gives each drag to one
    /// of them, so the grid moves in one direction at a time like a built-in list.
    /// Compose note: SwiftUI has no LazyColumn-in-LazyRow problem here; the inner LazyVStack
    /// stays lazy because the outer sideways scroll gives it a fixed height.
    private func grid(rows: [LiveChannel], guide: Guide?) -> some View {
        let totalWidth = CGFloat(hours * 60) * ppm
        let leading = (wide ? 48 : 20) + tileWidth + gap
        schedules.prepare(guide: guide, from: Int64(windowStart.timeIntervalSince1970), hours: hours)
        let tomorrowX = CGFloat(Calendar.current.startOfDay(for: now).addingTimeInterval(24 * 3600).timeIntervalSince(windowStart) / 60) * ppm
        let nowSeconds = Int64(now.timeIntervalSince1970)
        return ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                ruler(leading: leading, totalWidth: totalWidth)
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows, id: \.key) { channel in
                            let cells = schedules.cells(channel)
                            GuideRow(
                                channel: channel, channelID: ObjectIdentifier(channel), cells: cells, hasGuide: guide != nil,
                                nowStart: cells.first { $0.start <= nowSeconds && nowSeconds < $0.stop }?.start,
                                selected: selected?.channelKey == channel.key ? selected?.programmeStart : nil,
                                from: Int64(windowStart.timeIntervalSince1970), ppm: ppm, rowHeight: rowHeight,
                                tileWidth: tileWidth, leading: leading, totalWidth: totalWidth, wide: wide,
                                play: { play(channel, in: currentRows) },
                                select: { selected = Selection(channelKey: channel.key, programmeStart: $0) }
                            )
                            .equatable()
                        }
                    }
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            }
            .frame(width: leading + totalWidth, alignment: .leading)
            .overlay(alignment: .topLeading) { nowLine(leading: leading) }
            .clipped()
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.x + geo.contentInsets.leading >= tomorrowX
        } action: { _, tomorrow in
            showsTomorrow = tomorrow
        }
    }

    /// Times along the top, every half hour. Rows scroll up under it.
    private func ruler(leading: CGFloat, totalWidth: CGFloat) -> some View {
        let slots = Int(hours * 2)
        let nowX = CGFloat(now.timeIntervalSince(windowStart) / 60) * ppm
        return ZStack(alignment: .topLeading) {
            ForEach(0..<slots, id: \.self) { i in
                let time = windowStart.addingTimeInterval(Double(i) * 1800)
                Text(rulerLabel(time, first: i == 0))
                    .font(LumenFont.caption)
                    .foregroundStyle(LumenColors.textSecondary)
                    .fixedSize()
                    .offset(x: leading + CGFloat(i * 30) * ppm)
                    // Makes room for the time on the now line.
                    .opacity((nowX - 72...nowX + 34).contains(CGFloat(i * 30) * ppm) ? 0 : 1)
            }
        }
        .frame(width: leading + totalWidth, height: 28, alignment: .topLeading)
        .mask(alignment: .topLeading) { GuideColumnMask(leading: leading) }
    }

    private func rulerLabel(_ time: Date, first: Bool) -> String {
        let hourMinute = time.formatted(date: .omitted, time: .shortened)
        // "8:00 PM" once, then "8:30", "9:00"…; the day at midnight.
        if Calendar.current.component(.hour, from: time) == 0, Calendar.current.component(.minute, from: time) == 0 {
            return time.formatted(.dateTime.weekday(.abbreviated))
        }
        if first { return hourMinute }
        return time.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
    }

    /// The white line at now, from the ruler down; hidden behind the channel column.
    private func nowLine(leading: CGFloat) -> some View {
        let minutes = now.timeIntervalSince(windowStart) / 60
        let x = leading + CGFloat(minutes) * ppm
        return VStack(spacing: 0) {
            Text(now, format: .dateTime.hour().minute())
                .font(LumenFont.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(LumenColors.background)
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(height: 20)
                .background(.white, in: Capsule())
            Rectangle().fill(.white.opacity(0.85)).frame(width: 2)
        }
        .frame(width: 2)
        // Before the padding, so `geo` is the line itself: hidden once it reaches the channel column.
        .visualEffect { content, geo in
            content.opacity(geo.frame(in: .scrollView(axis: .horizontal)).minX < leading ? 0 : 1)
        }
        .padding(.leading, max(0, x - 1))
        .allowsHitTesting(false)
    }

    // MARK: iPad details

    private func panel(rows: [LiveChannel], guide: Guide?) -> some View {
        let channel = selected.flatMap { s in rows.first { $0.key == s.channelKey } } ?? rows.first
        let programme = selected.flatMap { self.programme($0, guide) } ?? channel.flatMap { guide?.nowNext($0, at: now)?.now }
        return HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                if let channel {
                    Text([channel.title, programme?.timeRange, programme?.relative(to: now)].compactMap { $0 }.joined(separator: " · "))
                        .font(LumenFont.callout)
                        .foregroundStyle(LumenColors.textSecondary)
                        .lineLimit(1)
                    Text(programme?.title ?? channel.title)
                        .font(LumenFont.largeTitle)
                        .foregroundStyle(LumenColors.textPrimary)
                        .lineLimit(1)
                    if let description = programme?.description_ {
                        Text(description)
                            .font(LumenFont.body)
                            .foregroundStyle(LumenColors.textPrimary.opacity(0.85))
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                    Button { play(channel, in: rows) } label: { Label("Watch", systemImage: "play.fill") }
                        .buttonStyle(PrimaryButtonStyle())
                } else {
                    Text("No channels here").font(LumenFont.title).foregroundStyle(LumenColors.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let channel {
                ZStack(alignment: .topLeading) {
                    ChannelArt(channel: channel, cornerRadius: 8)
                    if let preview {
                        PlayerLayerView(player: preview.player)
                            .opacity(preview.isBuffering ? 0 : 1)
                            .animation(.easeOut(duration: 0.3), value: preview.isBuffering)
                    }
                }
                .frame(width: 300, height: 169)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onTapGesture { play(channel, in: rows) }
            }
        }
        .padding(.top, 16)
        .frame(height: 185)
    }

    // MARK: Actions

    /// The rows on screen now (for zapping in the player).
    private var currentRows: [LiveChannel] {
        guard let playlist = store.selected, case .loaded(let loaded) = store.state(of: playlist) else { return [] }
        let favourites = store.favourites(in: playlist)
        let current: Source? = source ?? (favourites.isEmpty ? store.visibleLiveCategories(loaded, in: playlist).first.map { Source.category($0.key) } : Source.favourites)
        switch current {
        case .favourites: return favourites
        case .category(let name): return loaded.channelsByCategory[name] ?? []
        case nil: return []
        }
    }

    private func play(_ channel: LiveChannel, in rows: [LiveChannel]) {
        guard let index = rows.firstIndex(where: { $0.key == channel.key }) else { return }
        previewTask?.cancel()
        preview?.stop()
        playing = PlayerRoute(channels: rows, index: index)
    }

    private func programme(_ selection: Selection, _ guide: Guide?) -> Programme? {
        guard let start = selection.programmeStart, let playlist = store.selected,
              case .loaded(let loaded) = store.state(of: playlist),
              let channel = loaded.byKey[selection.channelKey] else { return nil }
        return guide?.schedule(tvgId: channel.tvgId).first { $0.start == start }
    }

    private func scroll(to date: Date) {
        let x = max(0, CGFloat(date.timeIntervalSince(windowStart) / 60) * ppm)
        withAnimation(.easeOut(duration: 0.35)) { position.scrollTo(x: x) }
    }

    /// iPad: the selected channel plays muted in the panel after 1.2 s (like the TV's preview).
    private func startPreview(_ channel: LiveChannel?) {
        previewTask?.cancel()
        guard let channel, playing == nil else { return }
        previewTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            let player = preview ?? LivePlayerModel(muted: true)
            preview = player
            player.play(channel.streamUrl, debounce: false)
        }
    }

    private func title(_ source: Source?, _ loaded: LoadedLibrary) -> String {
        switch source {
        case .favourites: "Favourites"
        case .category(let name): store.liveCategoryTitle(name, in: store.selected, loaded: loaded) ?? name
        case nil: "Channels"
        }
    }

    static func halfHour(before date: Date) -> Date {
        let seconds = date.timeIntervalSince1970
        return Date(timeIntervalSince1970: (seconds / 1800).rounded(.down) * 1800)
    }
}

/// The programmes on screen as plain Swift values, worked out once per channel: reading them from
/// the guide crosses into Kotlin, too slow to repeat on each redraw.
/// A class, so filling it in doesn't itself redraw the page.
@MainActor
private final class GuideSchedules {
    struct Cell: Equatable {
        let start: Int64
        let stop: Int64
        let title: String
    }

    private var guide: Guide?
    private var from: Int64 = 0
    private var to: Int64 = 0
    private var known: [String: [Cell]] = [:]

    func prepare(guide: Guide?, from: Int64, hours: Double) {
        guard guide !== self.guide || from != self.from else { return }
        self.guide = guide
        self.from = from
        to = from + Int64(hours * 3600)
        known = [:]
    }

    func cells(_ channel: LiveChannel) -> [Cell] {
        guard let guide else { return [] }
        let key = channel.key
        if let cells = known[key] { return cells }
        let cells = guide.between(tvgId: channel.tvgId, from: from, to: to).map {
            Cell(start: $0.start, stop: $0.stop, title: $0.title)
        }
        known[key] = cells
        return cells
    }
}

/// A mask that hides what scrolls into the channel column (with a short fade), so the
/// programmes and times disappear behind the tiles over the page's own background. A dark
/// strip behind the column did the same but showed as a darker band (Hayat 2026-10-31).
private struct GuideColumnMask: View {
    let leading: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: leading - 4)
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 12)
            Color.black
        }
        .pinnedToLeadingEdge()
    }
}

/// One channel's row. `Equatable`: when the page redraws (a tap, the half-minute tick), only the
/// rows that changed are rebuilt. The two actions are left out of the comparison.
private struct GuideRow: View, Equatable {
    let channel: LiveChannel
    let channelID: ObjectIdentifier
    let cells: [GuideSchedules.Cell]
    let hasGuide: Bool
    let nowStart: Int64?
    let selected: Int64?
    let from: Int64
    let ppm: CGFloat
    let rowHeight: CGFloat
    let tileWidth: CGFloat
    let leading: CGFloat
    let totalWidth: CGFloat
    let wide: Bool
    let play: () -> Void
    let select: (Int64) -> Void

    nonisolated static func == (a: GuideRow, b: GuideRow) -> Bool {
        a.channelID == b.channelID && a.cells == b.cells && a.hasGuide == b.hasGuide && a.nowStart == b.nowStart
            && a.selected == b.selected && a.from == b.from && a.ppm == b.ppm && a.rowHeight == b.rowHeight
            && a.tileWidth == b.tileWidth && a.leading == b.leading && a.totalWidth == b.totalWidth && a.wide == b.wide
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if cells.isEmpty {
                    cell(title: hasGuide ? "No guide info" : "", kind: .none, x: leading, width: totalWidth)
                }
                ForEach(cells, id: \.start) { p in
                    let left = max(leading + CGFloat(Double(p.start - from) / 60) * ppm, leading)
                    let end = leading + CGFloat(Double(p.stop - from) / 60) * ppm
                    cell(title: p.title,
                         kind: p.start == selected ? .selected : (p.start == nowStart ? .now : .normal),
                         x: left, width: end - left)
                        // Double-tap watches; a single tap (after the double-tap window) selects.
                        .onTapGesture(count: 2, perform: play)
                        .onTapGesture { select(p.start) }
                }
            }
            .frame(width: leading + totalWidth, height: rowHeight, alignment: .topLeading)
            // The channel stays at the left edge; the programmes vanish as they scroll under it.
            .mask(alignment: .topLeading) { GuideColumnMask(leading: leading) }
            Button(action: play) {
                ChannelArt(channel: channel, cornerRadius: 8)
                    .frame(width: tileWidth, height: rowHeight - 8)
            }
            .buttonStyle(TileButtonStyle())
            .padding(.top, 4)
            .padding(.leading, wide ? 48 : 20)
            .pinnedToLeadingEdge()
            .accessibilityLabel("Watch \(channel.title)")
        }
        .frame(width: leading + totalWidth, height: rowHeight, alignment: .topLeading)
    }

    private enum CellKind { case normal, now, selected, none }

    private func cell(title: String, kind: CellKind, x: CGFloat, width: CGFloat) -> some View {
        let w = max(0, width - 4)
        let edge = leading + 10 // the column's edge plus the cell's own padding
        return Text(title)
            .font(LumenFont.callout.weight(kind == .none ? .regular : .semibold))
            .foregroundStyle(kind == .selected ? LumenColors.background : (kind == .none ? LumenColors.textSecondary : LumenColors.textPrimary))
            .lineLimit(1)
        // Keeps the title readable when the programme began left of the screen. Moved as each frame
        // is drawn, like the channel tiles (`pinnedToLeadingEdge`), without rebuilding anything.
        .visualEffect { content, geo in
            content.offset(x: min(max(0, edge - geo.frame(in: .scrollView(axis: .horizontal)).minX), max(0, w - 60)))
        }
        .padding(.horizontal, 10)
        .frame(width: w, height: rowHeight - 8, alignment: .leading)
        .clipped()
        .background(
            kind == .selected ? Color.white : (kind == .now ? Color(hex: 0x343843) : (kind == .none ? .clear : LumenColors.surface)),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(Rectangle())
        .offset(x: x, y: 4)
    }
}

/// iPhone: the tapped programme, over the bottom of the grid.
private struct DetailsCard: View {
    let channel: LiveChannel
    let programme: Programme?
    let now: Date
    let watch: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Text(programme?.title ?? channel.title)
                    .font(LumenFont.headline)
                    .foregroundStyle(LumenColors.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LumenColors.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-12)
                .accessibilityLabel("Close")
            }
            Text([channel.title, programme?.timeRange, programme?.relative(to: now)].compactMap { $0 }.joined(separator: " · "))
                .font(LumenFont.callout)
                .foregroundStyle(LumenColors.textSecondary)
            if let description = programme?.description_ {
                Text(description)
                    .font(LumenFont.callout)
                    .foregroundStyle(LumenColors.textPrimary)
                    .lineLimit(3)
                    .padding(.top, 4)
            }
            Button(action: watch) { Label("Watch", systemImage: "play.fill") }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 8)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LumenColors.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private extension View {
    /// Keeps a view at the left edge of the visible grid while the programmes scroll sideways
    /// under it. Done in `visualEffect`, which runs as each frame is drawn (an offset from the
    /// scroll position in @State arrives a frame late). Never pushed left of the grid's own
    /// start: when you pull past the first half hour, the grid springs right and the channel
    /// column goes with it. Pinning it there too put it outside the grid, which cut the tiles off
    /// (Hayat's recording 2026-10-31).
    func pinnedToLeadingEdge() -> some View {
        visualEffect { content, geo in
            content.offset(x: max(0, -geo.frame(in: .scrollView(axis: .horizontal)).minX))
        }
    }
}
