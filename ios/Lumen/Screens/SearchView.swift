import Shared
import SwiftUI

/// Search across the playlist: channels, films and series. iPhone and iPad: the Search tab, whose
/// button turns into the search field. Mac: a layer over the open tab while the pill is a search
/// field.
struct SearchView: View {
    @Binding var query: String
    @Binding var path: NavigationPath
    @Environment(PlaylistStore.self) private var store
    @Environment(\.lumenWide) private var wide
    @State private var results = Results()
    /// What `results` are for. Until it's the text on screen, nothing says "Nothing matches".
    @State private var searched = ""
    @State private var playing: PlayerRoute?

    struct Results {
        var channels: [LiveChannel] = []
        var movies: [Movie] = []
        var series: [Series] = []
        var isEmpty: Bool { channels.isEmpty && movies.isEmpty && series.isEmpty }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if text.count < 2 {
                        hint("Search channels, films and series.")
                    } else if results.isEmpty {
                        if searched == text { hint("Nothing matches “\(query)”.") }
                    } else {
                        sections
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lumenGutter(wide)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .belowTopBar()
            .background(AmbientBackground())
            .tabPage("Search", settings: false)
            #if os(iOS)
            .searchable(text: $query, prompt: "Channels, films and series")
            .noAutoCapitals()
            .autocorrectionDisabled()
            #endif
            .modifier(Destinations(playlist: store.selected))
        }
        .playerCover($playing)
        // Waits for a short pause in typing, so posters aren't fetched for half a word.
        .task(id: text) {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let found = await search(text)
            guard !Task.isCancelled else { return }
            results = found
            searched = text
        }
    }

    private var text: String { query.trimmingCharacters(in: .whitespaces) }

    @ViewBuilder
    private var sections: some View {
        if !results.channels.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "Channels")
                VStack(spacing: 2) {
                    ChannelRows(channels: results.channels, playing: $playing, showCategory: true, loaded: loaded)
                }
                .padding(.horizontal, -12)
            }
        }
        if !results.movies.isEmpty {
            resultRow("Films") {
                ForEach(results.movies, id: \.id) { movie in
                    NavigationLink(value: movie) {
                        Poster(url: movie.posterUrl, title: movie.title, subtitle: movie.year.map { "\($0.intValue)" }, width: wide ? 150 : 108)
                            .zoomSource(ZoomID.movie(movie.id))
                    }
                    .posterMenu(movie: movie, playlist: store.selected)
                }
            }
        }
        if !results.series.isEmpty {
            resultRow("Series") {
                ForEach(results.series, id: \.id) { show in
                    NavigationLink(value: show) {
                        Poster(url: show.posterUrl, title: show.title, subtitle: show.year.map { "\($0.intValue)" }, width: wide ? 150 : 108)
                            .zoomSource(ZoomID.series(show.id))
                    }
                    .posterMenu(series: show, playlist: store.selected)
                }
            }
        }
    }

    private func resultRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12, content: content)
            }
            .buttonStyle(TileButtonStyle())
            .padding(.horizontal, wide ? -48 : -20)
            .contentMargins(.horizontal, wide ? 48 : 20, for: .scrollContent)
            .macRowArrows()
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(LumenFont.body).foregroundStyle(LumenColors.textSecondary)
    }

    private var loaded: LoadedLibrary? {
        guard let playlist = store.selected, case .loaded(let loaded) = store.state(of: playlist) else { return nil }
        return loaded
    }

    /// Looks through the titles in the background; only the matches are read here.
    private func search(_ text: String) async -> Results {
        guard text.count >= 2, let playlist = store.selected else { return Results() }
        var results = Results()
        if let loaded {
            let titles = loaded.titles
            results.channels = await PlaylistStore.background(.userInitiated) { titles.matches(text, limit: 20) }.map { loaded.channels[$0] }
        }
        if case .loaded(let index) = store.vodState(of: playlist) {
            let (movieTitles, seriesTitles) = (index.movieTitles, index.seriesTitles)
            let (movies, series) = await PlaylistStore.background(.userInitiated) {
                (movieTitles.closest(text, limit: 40), seriesTitles.closest(text, limit: 40))
            }
            results.movies = movies.map { index.movies[$0] }
            results.series = series.map { index.series[$0] }
        }
        return results
    }

    /// Film and series pages open inside the search layer.
    private struct Destinations: ViewModifier {
        let playlist: Playlist?

        @ViewBuilder
        func body(content: Content) -> some View {
            if let playlist {
                content.vodDestinations(playlist)
            } else {
                content
            }
        }
    }
}
