import SwiftUI

#if os(iOS)
/// Lumen's tabs: Live TV, Films, Series, My List and Search, in Apple's own tab bar (at the bottom
/// on iPhone, at the top on iPad). It fits five, so Settings is a gear on each tab (`tabPage`).
/// Until December 2026 this was a bar of our own, which broke at large text sizes and covered the
/// search field inside a category. The Mac has its own container (`Mac/MacRootView.swift`).
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab: AppTab = .live
    /// The tab open when the app was last used, opened again at launch (not Search).
    @AppStorage("lastTab") private var lastTab = AppTab.live.rawValue
    @State private var query = ""
    /// Film and series pages opened from the results.
    @State private var searchPath = NavigationPath()
    @Environment(PlaylistStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    /// A film or episode started from the Home Screen icon's "Continue watching".
    @State private var quickPlay: QuickPlay?

    private var wide: Bool { UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular }

    var body: some View {
        TabView(selection: $tab) {
            Tab(AppTab.live.title, systemImage: AppTab.live.icon, value: .live) { HomeView() }
            Tab(AppTab.movies.title, systemImage: AppTab.movies.icon, value: .movies) { VodTabView(kind: .movies) }
            Tab(AppTab.series.title, systemImage: AppTab.series.icon, value: .series) { VodTabView(kind: .series) }
            Tab(AppTab.myList.title, systemImage: AppTab.myList.icon, value: .myList) { MyListView() }
            Tab(value: .search, role: .search) { SearchView(query: $query, path: $searchPath) }
        }
        .searchOpensKeyboard()
        .environment(\.lumenWide, wide)
        .onAppear {
            if let saved = AppTab(rawValue: lastTab), AppTab.main.contains(saved) { tab = saved }
        }
        .onChange(of: tab) { _, tab in
            Haptics.select()
            if AppTab.main.contains(tab) { lastTab = tab.rawValue }
        }
        // The Home Screen icon's menu (`QuickActions`): at launch or coming back to the app.
        .onChange(of: QuickActions.shared.pending, initial: true) { _, action in
            guard let action else { return }
            QuickActions.shared.pending = nil
            Task { await perform(action) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { QuickActions.shared.refresh(store: store) }
        }
        .fullWindowCover(item: $quickPlay) { VodPlayerView(playback: $0.playback, playlist: $0.playlist) }
    }

    private func perform(_ action: QuickActions.Action) async {
        switch action {
        case .search:
            tab = .search
        case .resume(let key, let playlistID):
            guard let playlist = store.playlists.first(where: { $0.id == playlistID }),
                  let item = store.progress(key, in: playlist) else { return }
            tab = item.kind == .movie ? .movies : .series
            // At launch the films and series are still being read: wait for them (up to 20 s).
            for _ in 0..<80 {
                if case .loaded = store.vodState(of: playlist) { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            if let playback = await resumePlayback(item, store: store, playlist: playlist) {
                quickPlay = QuickPlay(playback: playback, playlist: playlist)
            }
        }
    }

    private struct QuickPlay: Identifiable {
        let playback: VodPlayback
        let playlist: Playlist
        var id: UUID { playback.id }
    }
}

private extension View {
    /// Tapping Search goes straight to typing (iOS 26; before that, tap the field).
    @ViewBuilder
    func searchOpensKeyboard() -> some View {
        if #available(iOS 26.0, *) {
            tabViewSearchActivation(.searchTabSelection)
        } else {
            self
        }
    }
}
#endif

enum AppTab: String, CaseIterable, Identifiable {
    case live, movies, series, myList, settings, search

    /// The four places to browse.
    static let main: [AppTab] = [.live, .movies, .series, .myList]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .live: "Live TV"
        case .movies: "Films"
        case .series: "Series"
        case .myList: "My List"
        case .settings: "Settings"
        case .search: "Search"
        }
    }

    var icon: String {
        switch self {
        case .live: "tv"
        case .movies: "film"
        case .series: "rectangle.stack"
        case .myList: "heart"
        case .settings: "gearshape"
        case .search: "magnifyingglass"
        }
    }
}

/// A tab with no playlist yet: Lumen ships with no channels (an App Store rule), so this is what
/// everyone sees first.
struct EmptyTab: View {
    let title: String
    let message: String
    @Environment(\.lumenWide) private var wide
    @State private var addingPlaylist = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                #if os(macOS)
                Text(title).font(LumenFont.largeTitle).foregroundStyle(LumenColors.textPrimary)
                #endif
                Text(message)
                    .font(LumenFont.body)
                    .foregroundStyle(LumenColors.textPrimary)
                    .frame(maxWidth: 340, alignment: .leading)
                Button("Add playlist") { addingPlaylist = true }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lumenGutter(wide)
        }
        .scrollBounceBehavior(.basedOnSize)
        .belowTopBar()
        .background(AmbientBackground())
        .sheet(isPresented: $addingPlaylist) { AddPlaylistView() }
    }
}

/// Loading, failed and "nothing to show" states, centred.
struct StatusMessage: View {
    let text: String
    var loading = false
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 16) {
            if loading { LoadingLine(maxWidth: 160) }
            Text(text)
                .font(LumenFont.body)
                .foregroundStyle(LumenColors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let retry {
                Button("Try again", action: retry).buttonStyle(GlassButtonStyle())
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmbientBackground())
    }
}

extension View {
    /// A tab's first page. iPhone and iPad: its title and the Settings gear in Apple's bar (iPad:
    /// the time too). Mac: no bar, the pill has all that.
    func tabPage(_ title: String, settings: Bool = true) -> some View { modifier(TabPage(title: title, hasSettings: settings)) }

    /// Mac: a page pushed inside a tab hides the top pill for its back button.
    @ViewBuilder
    func pushedPage() -> some View {
        #if os(macOS)
        modifier(PushedPage())
        #else
        self
        #endif
    }

    /// Mac: a tab's first page starts below the floating pill, while its background runs up behind it.
    @ViewBuilder
    func belowTopBar() -> some View {
        #if os(macOS)
        modifier(BelowTopBar())
        #else
        self
        #endif
    }
}

private struct TabPage: ViewModifier {
    let title: String
    let hasSettings: Bool
    @Environment(\.lumenWide) private var wide
    @State private var settingsOpen = false

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                if wide { clock }
                if hasSettings {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape") { settingsOpen = true }
                            .tint(LumenColors.textPrimary)
                    }
                }
            }
            .sheet(isPresented: $settingsOpen) { SettingsView() }
        #else
        content.navBar(.hidden)
        #endif
    }

    #if os(iOS)
    @ToolbarContentBuilder
    private var clock: some ToolbarContent {
        if #available(iOS 26.0, *) {
            // Plain text, not a glass button.
            ToolbarItem(placement: .topBarTrailing) { ClockView() }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) { ClockView() }
        }
    }
    #endif
}

extension View {
    /// Pull to refresh that says so when it fails. `action` gives back what went wrong, or nil.
    func pullToRefresh(_ action: @escaping () async -> String?) -> some View { modifier(PullToRefresh(action: action)) }
}

private struct PullToRefresh: ViewModifier {
    let action: () async -> String?
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .refreshable {
                let started = ContinuousClock.now
                let result = await action()
                // Offline fails at once, with the finger still pulling: an alert then cuts the
                // pull short and leaves the page stuck part-way down.
                if result != nil { try? await Task.sleep(until: started + .seconds(1.2)) }
                failure = result
            }
            .alert("Couldn't refresh", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
    }
}
