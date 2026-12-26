import Shared
import SwiftUI

enum VodKind { case movies, series }

/// The Films and Series tabs: Continue watching, then a row of posters per provider category
/// (30 each, "See all" for the rest), as on the TV but without its focus-driven hero.
struct VodTabView: View {
    let kind: VodKind
    @Environment(PlaylistStore.self) private var store
    @Environment(\.lumenWide) private var wide

    private var title: String { kind == .movies ? "Films" : "Series" }

    var body: some View {
        NavigationStack {
            Group {
                if let playlist = store.selected {
                    content(playlist)
                        .vodDestinations(playlist)
                } else {
                    EmptyTab(title: title, message: "Films and series from your Xtream login show up here.")
                }
            }
            .tabPage(title)
        }
    }

    @ViewBuilder
    private func content(_ playlist: Playlist) -> some View {
        switch store.vodState(of: playlist) {
        case .idle, .loading:
            StatusMessage(text: kind == .movies ? "Loading films…" : "Loading series…", loading: true)
        case .unavailable:
            StatusMessage(text: "Films and series come with an Xtream login. This playlist is an M3U link.")
        case .failed(let error):
            StatusMessage(text: error) { Task { await store.loadVod(playlist) } }
        case .loaded(let index):
            ScrollView {
                LazyVStack(alignment: .leading, spacing: wide ? 36 : 28) {
                    #if os(macOS)
                    Text(title).font(LumenFont.largeTitle).foregroundStyle(LumenColors.textPrimary).lumenGutter(wide)
                    #endif
                    // No big backdrop here: on the TV it follows the focused poster, but a touch
                    // screen has no focus, so it would just be one fixed title (Hayat 2026-10-31).
                    ContinueWatchingRow(kind: kind, playlist: playlist, index: index)
                    if kind == .movies {
                        ForEach(visible(index.movieCategories, playlist), id: \.id) { category in
                            let movies = index.moviesByCategory[category.id] ?? []
                            PosterRow(category: category, title: store.vodCategoryTitle(category, .movies, in: playlist),
                                      route: VodCategoryRoute(category: category, kind: .movies)) {
                                ForEach(movies.prefix(30), id: \.id) { movie in
                                    NavigationLink(value: movie) {
                                        Poster(url: movie.posterUrl, title: movie.title, subtitle: movie.year.map { "\($0.intValue)" }, width: wide ? 160 : 116)
                                            .zoomSource(ZoomID.movie(movie.id))
                                    }
                                    .posterMenu(movie: movie, playlist: playlist)
                                }
                            }
                        }
                    } else {
                        ForEach(visible(index.seriesCategories, playlist), id: \.id) { category in
                            let series = index.seriesByCategory[category.id] ?? []
                            PosterRow(category: category, title: store.vodCategoryTitle(category, .series, in: playlist),
                                      route: VodCategoryRoute(category: category, kind: .series)) {
                                ForEach(series.prefix(30), id: \.id) { show in
                                    NavigationLink(value: show) {
                                        Poster(url: show.posterUrl, title: show.title, subtitle: show.year.map { "\($0.intValue)" }, width: wide ? 160 : 116)
                                            .zoomSource(ZoomID.series(show.id))
                                    }
                                    .posterMenu(series: show, playlist: playlist)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .belowTopBar()
            .pullToRefresh { await store.refreshFilms(playlist) }
            .background(AmbientBackground())
        }
    }

    /// Leaves out the categories hidden in Settings → Categories.
    private func visible(_ categories: [VodCategory], _ playlist: Playlist) -> [VodCategory] {
        categories.filter { !store.isHidden(store.vodCategoryKey($0, kind), in: playlist) }
    }
}

extension View {
    /// Where film, series and "See all" links go, for any NavigationStack showing posters.
    func vodDestinations(_ playlist: Playlist) -> some View { modifier(VodDestinations(playlist: playlist)) }

    /// Marks a poster or card as where its film or series page zooms out of (`ZoomID`).
    func zoomSource(_ id: String) -> some View { modifier(ZoomSource(id: id)) }
}

/// Film and series pages zoom out of the poster you tapped and back into it, as in Apple's TV
/// app (iOS 18's zoom transition; swiping down on the page shrinks it back). The namespace is
/// handed down so every poster in this stack, "See all" grids included, can be a source.
private struct VodDestinations: ViewModifier {
    let playlist: Playlist
    @Namespace private var zoom
    /// Started from a poster's long-press menu, without opening its page.
    @State private var quickPlay: VodPlayback?

    func body(content: Content) -> some View {
        content
            .environment(\.vodZoom, zoom)
            .environment(\.playVod, PlayVodAction { quickPlay = $0 })
            .navigationDestination(for: Movie.self) {
                MovieDetailView(movie: $0, playlist: playlist).pushedPage()
                    .zoomOpen(from: ZoomID.movie($0.id), in: zoom)
            }
            .navigationDestination(for: Series.self) {
                SeriesDetailView(series: $0, playlist: playlist).pushedPage()
                    .zoomOpen(from: ZoomID.series($0.id), in: zoom)
            }
            .navigationDestination(for: VodCategoryRoute.self) {
                VodGridView(route: $0, playlist: playlist).pushedPage()
                    .environment(\.vodZoom, zoom)
                    .environment(\.playVod, PlayVodAction { quickPlay = $0 })
            }
            .fullWindowCover(item: $quickPlay) { VodPlayerView(playback: $0, playlist: playlist) }
    }
}

enum ZoomID {
    static func movie(_ id: String) -> String { "m:\(id)" }
    static func series(_ id: String) -> String { "s:\(id)" }
}

private struct ZoomSource: ViewModifier {
    let id: String
    @Environment(\.vodZoom) private var zoom

    func body(content: Content) -> some View {
        if let zoom { content.matchedTransitionSource(id: id, in: zoom) } else { content }
    }
}

extension EnvironmentValues {
    /// The zoom transition's namespace in a stack that shows posters (`vodDestinations`).
    @Entry var vodZoom: Namespace.ID? = nil
}

struct VodCategoryRoute: Hashable {
    let category: VodCategory
    let kind: VodKind
}

/// The glass heart: filled while the title is in My List.
struct MyListButton: View {
    let inList: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: inList ? "heart.fill" : "heart")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(GlassButtonStyle())
        .accessibilityLabel(inList ? "Remove from My List" : "Add to My List")
    }
}

/// A category's title (with its 4K tag) and "See all", over a sideways row of posters.
struct PosterRow<Content: View>: View {
    let category: VodCategory
    /// The user's name for it, else the tidied provider name.
    let title: String
    let route: VodCategoryRoute
    @ViewBuilder let content: () -> Content
    @Environment(\.lumenWide) private var wide

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(LumenFont.title).foregroundStyle(LumenColors.textPrimary)
                    .lineLimit(1)
                if let quality = category.quality { QualityTag(text: quality) }
                Spacer()
                NavigationLink("See all", value: route)
                    .font(LumenFont.body)
                    .foregroundStyle(LumenColors.accent)
                    .buttonStyle(.plain)
            }
            .lumenGutter(wide)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: wide ? 18 : 12) { content() }
                    .lumenGutter(wide)
            }
            .macRowArrows()
            .buttonStyle(TileButtonStyle())
        }
    }
}

/// A 2:3 poster with the title underneath. Without artwork the title is on the tile instead, so
/// it's never shown twice.
struct Poster: View {
    let url: String?
    let title: String
    var subtitle: String?
    var width: CGFloat = 116

    private var hasArt: Bool { url.flatMap(URL.init(string:)) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PosterImage(url: url, title: title)
                .frame(width: width, height: width * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            if hasArt {
                Text(title)
                    .font(LumenFont.caption)
                    .foregroundStyle(LumenColors.textPrimary)
                    .lineLimit(1)
                    .padding(.top, 4)
            }
            if let subtitle {
                Text(subtitle).font(LumenFont.caption).foregroundStyle(LumenColors.textSecondary)
                    .padding(.top, hasArt ? 0 : 4)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: ", "))
    }
}

struct PosterImage: View {
    let url: String?
    let title: String

    var body: some View {
        if let url, let parsed = URL(string: url) {
            GeometryReader { _ in CachedImage(url: parsed, shimmer: true) { LumenColors.surface } }
        } else {
            LumenColors.surface.overlay {
                Text(title)
                    .font(LumenFont.headline)
                    .foregroundStyle(LumenColors.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(5)
                    .minimumScaleFactor(0.7)
                    .padding(8)
            }
        }
    }
}

/// Unfinished films (or series) of this tab, most recent first, as wide pictures with the
/// progress, the title and how long is left underneath. Hold to remove.
struct ContinueWatchingRow: View {
    let kind: VodKind
    let playlist: Playlist
    let index: VodIndex
    @Environment(PlaylistStore.self) private var store
    @Environment(\.lumenWide) private var wide

    var body: some View {
        let items = store.continueWatching(kind == .movies ? .movie : .series, in: playlist)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Continue watching")
                    .font(LumenFont.title)
                    .foregroundStyle(LumenColors.textPrimary)
                    .lumenGutter(wide)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: wide ? 18 : 12) {
                        ForEach(items, id: \.key) { item in
                            link(for: item)
                                .contextMenu {
                                    Button("Remove from Continue watching", systemImage: "xmark", role: .destructive) {
                                        store.removeProgress(item.key, in: playlist)
                                    }
                                }
                        }
                    }
                    .lumenGutter(wide)
                }
                .macRowArrows()
                .buttonStyle(TileButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func link(for item: WatchProgress) -> some View {
        // A finished episode stands for the next one (see `continueWatching`).
        let upNext = item.finished ? item.next : nil
        let left = item.duration > item.position && upNext == nil ? minutesLeft(max(1, Int((item.duration - item.position) / 60))) : nil
        let card = ContinueCard(url: backdrop(for: item), title: upNext ?? item.title,
                                progress: upNext == nil ? item.fraction : nil, left: left, width: wide ? 300 : 240)
        if let id = item.movieId, let movie = index.movieById[id] {
            NavigationLink(value: movie) { card.zoomSource(ZoomID.movie(movie.id)) }
        } else if let id = item.seriesId, let series = index.seriesById[id] {
            NavigationLink(value: series) { card.zoomSource(ZoomID.series(series.id)) }
        }
    }

    private func backdrop(for item: WatchProgress) -> String? {
        if let id = item.seriesId, let series = index.seriesById[id] { return series.backdropUrl ?? item.posterUrl }
        return item.posterUrl
    }
}

/// Continue watching's picture, progress and "Arrival · 44 min left".
private struct ContinueCard: View {
    let url: String?
    let title: String
    let progress: Double?
    let left: String?
    let width: CGFloat

    var body: some View {
        let hasArt = url.flatMap(URL.init(string:)) != nil
        VStack(alignment: .leading, spacing: 8) {
            PosterImage(url: url, title: title)
                .frame(width: width, height: width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            if let progress { ProgressLine(fraction: progress) }
            Text([hasArt ? title : nil, left ?? (progress == nil ? "Next episode" : nil)].compactMap { $0 }.joined(separator: " · "))
                .font(LumenFont.caption)
                .foregroundStyle(LumenColors.textPrimary)
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, left].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The film player's Continue watching: a 16:9 card with the title on the picture and a progress line.
struct WideCard: View {
    let url: String?
    let title: String
    var progress: Double?
    var width: CGFloat = 230

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PosterImage(url: url, title: title)
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(LumenFont.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.5), radius: 4)
                if let progress { ProgressLine(fraction: progress, height: 3, track: .white.opacity(0.3)) }
            }
            .padding(10)
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// "See all": every film or series in a category, as a grid.
struct VodGridView: View {
    let route: VodCategoryRoute
    let playlist: Playlist
    @Environment(PlaylistStore.self) private var store
    @State private var search = ""
    /// Positions in the category that match `search`; nil shows everything.
    @State private var matches: [Int]?
    /// The category's titles, prepared on the first search.
    @State private var titles: TitleIndex?
    @Environment(\.lumenWide) private var wide

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: wide ? 150 : 108), spacing: 12, alignment: .top)], spacing: 18) {
                if case .loaded(let index) = store.vodState(of: playlist) {
                    if route.kind == .movies {
                        let items = filter(index.moviesByCategory[route.category.id] ?? [])
                        // Positions as ids: reading thousands of ids goes through Kotlin on each redraw.
                        ForEach(items.indices, id: \.self) { i in
                            let movie = items[i]
                            NavigationLink(value: movie) {
                                Poster(url: movie.posterUrl, title: movie.title, subtitle: movie.year.map { "\($0.intValue)" }, width: wide ? 150 : 108)
                                    .zoomSource(ZoomID.movie(movie.id))
                            }
                            .posterMenu(movie: movie, playlist: playlist)
                        }
                    } else {
                        let items = filter(index.seriesByCategory[route.category.id] ?? [])
                        // Positions as ids: reading thousands of ids goes through Kotlin on each redraw.
                        ForEach(items.indices, id: \.self) { i in
                            let show = items[i]
                            NavigationLink(value: show) {
                                Poster(url: show.posterUrl, title: show.title, subtitle: show.year.map { "\($0.intValue)" }, width: wide ? 150 : 108)
                                    .zoomSource(ZoomID.series(show.id))
                            }
                            .posterMenu(series: show, playlist: playlist)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(wide ? 48 : 16)
        }
        .background(AmbientBackground())
        .navBar(.visible)
        .inlineTitle()
        .navigationTitle(store.vodCategoryTitle(route.category, route.kind, in: playlist))
        .modifier(CategorySearch(text: $search, prompt: "Search \(store.vodCategoryTitle(route.category, route.kind, in: playlist))"))
        .task(id: search) {
            let text = search
            guard !text.isEmpty else { matches = nil; return }
            if titles == nil, case .loaded(let index) = store.vodState(of: playlist) {
                let (id, films) = (route.category.id, route.kind == .movies)
                titles = await PlaylistStore.background(.userInitiated) {
                    TitleIndex(films ? (index.moviesByCategory[id] ?? []).map(\.title) : (index.seriesByCategory[id] ?? []).map(\.title))
                }
            }
            guard !Task.isCancelled else { return }
            matches = titles?.matches(text)
        }
        // A refresh can change the category's films while it's open: prepare the titles again.
        .onChange(of: categoryCount) { titles = nil; matches = nil; search = "" }
    }

    private var categoryCount: Int {
        guard case .loaded(let index) = store.vodState(of: playlist) else { return 0 }
        return index.moviesByCategory[route.category.id]?.count ?? index.seriesByCategory[route.category.id]?.count ?? 0
    }

    private func filter<T>(_ items: [T]) -> [T] {
        guard let matches else { return items }
        return matches.compactMap { items.indices.contains($0) ? items[$0] : nil }
    }
}

/// The field under the category's title, always showing. (iPhone's default place for it is the
/// bottom, where the old tab bar covered it.)
private struct CategorySearch: ViewModifier {
    @Binding var text: String
    let prompt: String

    func body(content: Content) -> some View {
        #if os(iOS)
        content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        #else
        content.modifier(PageSearch(text: $text, prompt: prompt))
        #endif
    }
}
