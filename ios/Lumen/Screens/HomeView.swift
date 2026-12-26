import Shared
import SwiftUI

/// The Live TV tab's first screen: what's on your channels now (`DESIGN.md`). The chosen favourite
/// leads with its programme over a wash of the channel's colour; the others follow as a list with
/// what's on, how long is left and what's next. Tap to watch (zapping through favourites); hold to
/// move or remove. With no favourites yet, the first category's channels with a star to tap.
struct HomeView: View {
    @Environment(PlaylistStore.self) private var store
    @Environment(\.lumenWide) private var wide
    @State private var playing: PlayerRoute?
    /// The favourite at the top: the last one watched (the TV uses the focused card; a touch
    /// screen has no focus, so it follows what you tap).
    @AppStorage("homeHeroKey") private var heroKey = ""
    @State private var editingFavourites = false
    /// Started with no favourites and still starring channels: the list stays put, instead of
    /// turning into the favourites page at the first star. Done, or leaving the page, ends it.
    @State private var choosing = false

    var body: some View {
        NavigationStack {
            Group {
                if let playlist = store.selected {
                    content(playlist)
                } else {
                    EmptyTab(title: "Live TV", message: "Lumen plays the channels from your own TV provider. Add your login or playlist link to start.")
                }
            }
            .tabPage("Live TV")
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .allChannels: LiveChannelsView().pushedPage()
                case .guide: GuideView().pushedPage()
                }
            }
        }
        .playerCover($playing)
    }

    @ViewBuilder
    private func content(_ playlist: Playlist) -> some View {
        switch store.state(of: playlist) {
        case .idle, .loading:
            StatusMessage(text: "Loading channels…", loading: true)
        case .failed(let message):
            StatusMessage(text: message) { Task { await store.refreshEverything(playlist) } }
        case .loaded(let loaded):
            let favourites = store.favourites(in: playlist)
            let hero = favourites.first { $0.key == heroKey } ?? favourites.first
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !wide { date }
                    if let hero, !choosing {
                        // Redraws on the minute, so the progress lines and minutes left move.
                        TimelineView(.everyMinute) { context in
                            VStack(alignment: .leading, spacing: 0) {
                                heroView(hero, loaded: loaded, favourites: favourites, at: context.date)
                                onNow(favourites, hero: hero, playlist: playlist, at: context.date)
                            }
                        }
                    } else {
                        chooser(loaded, playlist: playlist, chosen: !favourites.isEmpty)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lumenGutter(wide)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .belowTopBar()
            .pullToRefresh { await store.refreshEverything(playlist) }
            .background(AmbientBackground(tint: choosing ? nil : hero.map { ChannelLogos.shared.glow($0) }))
            .sheet(isPresented: $editingFavourites) { FavouritesEditView(playlist: playlist) }
            .onChange(of: favourites.isEmpty, initial: true) { _, none in if none { choosing = true } }
            .onDisappear { if !favourites.isEmpty { choosing = false } }
        }
    }

    /// iPhone only (iPadOS shows the date at the top left).
    private var date: some View {
        Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
            .font(LumenFont.callout)
            .foregroundStyle(LumenColors.textPrimary.opacity(0.7))
    }

    private func heroView(_ channel: LiveChannel, loaded: LoadedLibrary, favourites: [LiveChannel], at date: Date) -> some View {
        let guide = store.nowNext(channel, at: date)
        // The programme leads; the channel does when the guide doesn't know what's on.
        let about: [String?] = guide?.now.map { [channel.title, $0.relative(to: date), guide?.next?.startsLine] }
            ?? [categoryTitle(channel, loaded), guide?.next?.startsLine]
        return VStack(alignment: .leading, spacing: 8) {
            Text(guide?.now?.title ?? channel.title)
                .font(LumenFont.largeTitle)
                .foregroundStyle(LumenColors.textPrimary)
                .lineLimit(2)
                .contentTransition(.opacity)
            Text(about.compactMap { $0 }.joined(separator: " · "))
                .font(LumenFont.callout)
                .foregroundStyle(LumenColors.textPrimary.opacity(0.75))
                .lineLimit(2)
            if let now = guide?.now {
                ProgressLine(fraction: now.progress(at: date))
                    .frame(maxWidth: wide ? 480 : .infinity)
                    .padding(.top, 4)
            }
            HStack(spacing: 12) {
                Button { play(channel, in: favourites) } label: { Label("Watch", systemImage: "play.fill") }
                    .buttonStyle(PrimaryButtonStyle())
                NavigationLink("TV guide", value: HomeRoute.guide)
                    .buttonStyle(GlassButtonStyle())
            }
            .padding(.top, 8)
        }
        .padding(.top, wide ? 32 : 24)
        .padding(.bottom, 32)
        .animation(.easeOut(duration: 0.25), value: channel.key)
    }

    private func onNow(_ favourites: [LiveChannel], hero: LiveChannel, playlist: Playlist, at date: Date) -> some View {
        let others = favourites.filter { $0.key != hero.key }
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("On now").font(LumenFont.title).foregroundStyle(LumenColors.textPrimary)
                Spacer()
                NavigationLink("All channels", value: HomeRoute.allChannels)
                    .font(LumenFont.body)
                    .foregroundStyle(LumenColors.accent)
                    .buttonStyle(.plain)
            }
            if others.isEmpty {
                Text("Star more channels in All channels to see them here.")
                    .font(LumenFont.callout)
                    .foregroundStyle(LumenColors.textSecondary)
            }
            rows(others) { channel in
                Button { play(channel, in: favourites) } label: { OnNowRow(channel: channel, date: date) }
                    .buttonStyle(TileButtonStyle())
                    .contextMenu {
                        Button("Watch", systemImage: "play.fill") { play(channel, in: favourites) }
                        Button("Move…", systemImage: "arrow.up.arrow.down") { editingFavourites = true }
                        Button("Remove from favourites", systemImage: "star.slash", role: .destructive) {
                            store.toggleFavourite(channel, in: playlist)
                        }
                    }
            }
        }
    }

    /// One column on iPhone, two on iPad and Mac.
    private func rows<Row: View>(_ channels: [LiveChannel], @ViewBuilder row: @escaping (LiveChannel) -> Row) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 32, alignment: .top), count: wide ? 2 : 1),
                  alignment: .leading, spacing: 24) {
            ForEach(channels, id: \.key) { row($0) }
        }
    }

    /// No favourites yet: channels to star, already showing what's on.
    @ViewBuilder
    private func chooser(_ loaded: LoadedLibrary, playlist: Playlist, chosen: Bool) -> some View {
        let first = store.visibleLiveCategories(loaded, in: playlist).first
        let channels = Array((first.flatMap { loaded.channelsByCategory[$0.key] } ?? []).prefix(30))
        VStack(alignment: .leading, spacing: 16) {
            Text("Tap the star next to channels you watch. They’ll be here with what’s on now.")
                .font(LumenFont.body)
                .foregroundStyle(LumenColors.textPrimary)
                .frame(maxWidth: 460, alignment: .leading)
            HStack(spacing: 12) {
                if chosen {
                    Button("Done") { withAnimation(.easeOut(duration: 0.25)) { choosing = false } }
                        .buttonStyle(PrimaryButtonStyle())
                } else {
                    NavigationLink("TV guide", value: HomeRoute.guide).buttonStyle(PrimaryButtonStyle())
                }
                NavigationLink("All channels", value: HomeRoute.allChannels).buttonStyle(GlassButtonStyle())
            }
            Text("On now").font(LumenFont.title).foregroundStyle(LumenColors.textPrimary).padding(.top, 16)
            TimelineView(.everyMinute) { context in
                rows(channels) { channel in
                    HStack(alignment: .top, spacing: 4) {
                        Button {
                            playing = PlayerRoute(channels: channels, index: channels.firstIndex { $0.key == channel.key } ?? 0)
                        } label: {
                            OnNowRow(channel: channel, date: context.date)
                        }
                        .buttonStyle(TileButtonStyle())
                        FavouriteStar(channel: channel, playlist: playlist)
                    }
                }
            }
        }
        .padding(.top, wide ? 32 : 20)
    }

    private func play(_ channel: LiveChannel, in favourites: [LiveChannel]) {
        heroKey = channel.key
        playing = PlayerRoute(channels: favourites, index: favourites.firstIndex { $0.key == channel.key } ?? 0)
    }

    private func categoryTitle(_ channel: LiveChannel, _ loaded: LoadedLibrary) -> String? {
        guard let name = channel.categoryName else { return nil }
        return loaded.categories.first { $0.name == name }?.title
    }
}

enum HomeRoute: Hashable { case allChannels, guide }

/// A channel with what's on it: the programme, how long is left, its progress and what's next.
struct OnNowRow: View {
    let channel: LiveChannel
    let date: Date
    @Environment(PlaylistStore.self) private var store

    var body: some View {
        let guide = store.nowNext(channel, at: date)
        HStack(alignment: .top, spacing: 12) {
            ChannelArt(channel: channel, cornerRadius: 8).frame(width: 96, height: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text(guide?.now?.title ?? channel.title)
                    .font(LumenFont.headline)
                    .foregroundStyle(LumenColors.textPrimary)
                if let now = guide?.now {
                    Text(now.relative(to: date))
                        .font(LumenFont.callout)
                        .foregroundStyle(LumenColors.textSecondary)
                    ProgressLine(fraction: now.progress(at: date)).padding(.vertical, 2)
                }
                if let next = guide?.next {
                    Text(next.startsLine)
                        .font(LumenFont.caption)
                        .foregroundStyle(LumenColors.textSecondary)
                } else if guide?.now == nil {
                    Text("No guide for this channel")
                        .font(LumenFont.caption)
                        .foregroundStyle(LumenColors.textSecondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([channel.title, guide?.now?.title, guide?.now?.relative(to: date), guide?.next.map { "Next, \($0.startsLine)" }]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

extension Programme {
    /// "20:20 Casualty".
    var startsLine: String { "\(startDate.formatted(date: .omitted, time: .shortened)) \(title)" }
}

/// Adds the channel to favourites or takes it out.
struct FavouriteStar: View {
    let channel: LiveChannel
    let playlist: Playlist
    @Environment(PlaylistStore.self) private var store

    var body: some View {
        let on = store.isFavourite(channel, in: playlist)
        Button { store.toggleFavourite(channel, in: playlist) } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 19))
                .foregroundStyle(LumenColors.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 54)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Remove \(channel.title) from favourites" : "Add \(channel.title) to favourites")
    }
}

/// Tiles shrink a little while pressed (the touch version of the TV's focus lift).
struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(LumenMotion.press, value: configuration.isPressed)
            .macHoverLift()
    }
}
