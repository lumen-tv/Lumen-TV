#if os(macOS)
import SwiftUI

/// The Mac window: the tabs under a floating pill with search, Settings and the clock. (iPhone and
/// iPad use Apple's own tab bar, `Screens/RootView.swift`. A Mac tab view would be a sidebar or a
/// row of small toolbar buttons.)
struct RootView: View {
    @State private var tab: AppTab = .live
    /// The tab open when the app was last used, opened again at launch (not Settings).
    @AppStorage("lastTab") private var lastTab = AppTab.live.rawValue
    /// Tabs opened so far. Each stays alive once opened (hidden, not removed), so switching back
    /// keeps its scroll position and pushed pages, as a real tab bar does.
    @State private var opened: Set<AppTab> = [.live]
    /// Bumped when the open tab's button is tapped again: the tab is rebuilt on its first page
    /// (pushed pages gone, back at the top), as in Apple's own apps (Hayat 2026-11-03).
    @State private var resets: [AppTab: Int] = [:]
    /// The bar is in search mode: it has turned into a search field and the results cover the
    /// open tab (no separate search page, Hayat 2026-10-31).
    @State private var searching = false
    @State private var query = ""
    /// Film and series pages opened from the results.
    @State private var searchPath = NavigationPath()
    /// A pushed page is showing, so the floating pill steps aside for its back button.
    @State private var topBarHidden = false
    @State private var topBarHeight: CGFloat = 86
    @Environment(PlaylistStore.self) private var store
    @State private var windowSize = CGSize(width: 1440, height: 900)

    var body: some View {
        // The pill floats over the page, as on the TV, so each page's colours and pictures run up
        // to the top of the window. Tab pages leave room for it themselves (`.belowTopBar()`);
        // pushed pages (a film, All channels, the guide…) hide it and use their back button
        // (`.pushedPage()`).
        ZStack(alignment: .top) {
            ZStack {
                ForEach(AppTab.allCases) { item in
                    if opened.contains(item) {
                        let showing = tab == item && !searching
                        screen(for: item)
                            .environment(\.tabShowing, showing)
                            .id(resets[item, default: 0])
                            .transition(.opacity)
                            .opacity(tab == item ? 1 : 0)
                            .allowsHitTesting(tab == item)
                            .accessibilityHidden(tab != item)
                            // Only the open tab may hide the bar, and not while searching over it.
                            .transformPreference(TopBarHiddenKey.self) { if !showing { $0 = false } }
                    }
                }
                if searching {
                    SearchView(query: $query, path: $searchPath)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.topBarSpace, topBarHeight)
            if !topBarHidden {
                TopTabBar(tab: tab, select: select, searching: searching, query: $query,
                          search: startSearch, cancel: endSearch)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topBarHeight = $0 }
                    .transition(.opacity)
            }
        }
        .background(AmbientBackground())
        .onPreferenceChange(TopBarHiddenKey.self) { topBarHidden = $0 }
        .animation(.easeOut(duration: 0.2), value: topBarHidden)
        // Mac: the players fill the window above everything (`PlayerStage`), the menu bar can
        // open a tab, and the backgrounds follow the window's size.
        .playerStage()
        .formStyle(.grouped)
        .macUpdateAlerts()
        .onChange(of: MacMenu.shared.requestedTab) { _, requested in
            guard let requested else { return }
            MacMenu.shared.requestedTab = nil
            if searching { endSearch() }
            if requested != tab { select(requested) }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { windowSize = $0 }
        .environment(\.screenSize, windowSize)
        .environment(\.lumenWide, true)
        .onAppear {
            if let saved = AppTab(rawValue: lastTab), saved != tab {
                opened.insert(saved)
                tab = saved
            }
        }
        // The File menu's Search.
        .onChange(of: QuickActions.shared.pending, initial: true) { _, action in
            guard action != nil else { return }
            QuickActions.shared.pending = nil
            if !searching { startSearch() }
        }
    }

    private func select(_ item: AppTab) {
        if searching {
            endSearch()
        } else if item == tab {
            // Already open: back to its first page.
            Haptics.select()
            withAnimation(.easeOut(duration: 0.25)) { resets[item, default: 0] += 1 }
            return
        }
        if item != tab { Haptics.select() }
        opened.insert(item)
        tab = item
        if item != .settings { lastTab = item.rawValue }
    }

    private func startSearch() {
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) { searching = true }
    }

    private func endSearch() {
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
            searching = false
            query = ""
            searchPath = NavigationPath()
        }
    }

    @ViewBuilder
    private func screen(for item: AppTab) -> some View {
        switch item {
        case .live: HomeView()
        case .movies: VodTabView(kind: .movies)
        case .series: VodTabView(kind: .series)
        case .myList: MyListView()
        case .settings: SettingsView()
        case .search: EmptyView() // the pill itself (`SearchView` over the open tab)
        }
    }
}

/// The TV's top bar. One centred glass pill (search · tabs · settings) and the clock.
struct TopTabBar: View {
    let tab: AppTab
    let select: (AppTab) -> Void
    let searching: Bool
    @Binding var query: String
    let search: () -> Void
    let cancel: () -> Void

    var body: some View {
        ZStack {
            HStack(spacing: 4) {
                if searching {
                    // The pill widens into a search field; the tabs fold away until Cancel.
                    BarSearchField(text: $query, font: LumenFont.body)
                        .padding(.leading, 14)
                        .frame(width: 460)
                        .transition(.opacity)
                    pillButton(on: true, label: "Cancel", action: cancel) {
                        Text("Cancel").font(LumenFont.body)
                    }
                    .transition(.opacity)
                } else {
                    pillButton(on: false, label: "Search", action: search) {
                        Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold))
                    }
                    ForEach(AppTab.main) { item in
                        pillButton(on: item == tab, label: item.title, action: { select(item) }) {
                            Text(item.title).font(LumenFont.body)
                        }
                    }
                    .transition(.opacity)
                    pillButton(on: tab == .settings, label: "Settings", action: { select(.settings) }) {
                        Image(systemName: "gearshape").font(.system(size: 17, weight: .semibold))
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: 41)
            .padding(6)
            .background(.ultraThinMaterial.opacity(0.6), in: Capsule())
            .glass(cornerRadius: 999)
            HStack {
                Spacer()
                ClockView()
            }
        }
        .padding(.horizontal, 48)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .animation(.easeOut(duration: 0.18), value: tab)
    }

    private func pillButton<C: View>(on: Bool, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content()
                .foregroundStyle(on ? LumenColors.textPrimary : LumenColors.textSecondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 9)
                .background(on ? Color.white.opacity(0.16) : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The search field inside the tab bar: takes the keyboard as soon as it appears.
struct BarSearchField: View {
    @Binding var text: String
    let font: Font
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LumenColors.textSecondary)
            TextField("Search", text: $text,
                      prompt: Text("Channels, films and series").foregroundStyle(LumenColors.textTertiary))
                .font(font)
                .foregroundStyle(LumenColors.textPrimary)
                .noAutoCapitals()
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(LumenColors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear {
            // After the bar's expand animation has started, so the keyboard doesn't fight it.
            // Not when coming back from a film opened from the results.
            if text.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true } }
        }
    }
}

/// Set by pushed pages, which hide the floating top pill (they have a back button instead).
struct TopBarHiddenKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct PushedPage: ViewModifier {
    @Environment(\.tabShowing) private var showing

    func body(content: Content) -> some View {
        content
            .preference(key: TopBarHiddenKey.self, value: true)
            .navigationBarBackButtonHidden(!showing)
    }
}

/// A pushed page's search field, in the window's toolbar only while its tab is open. It hangs on a
/// view behind the page, so taking it away doesn't rebuild the page or lose its scroll position.
struct PageSearch: ViewModifier {
    @Binding var text: String
    let prompt: String
    @Environment(\.tabShowing) private var showing

    func body(content: Content) -> some View {
        content.background {
            if showing { Color.clear.searchable(text: $text, prompt: prompt) }
        }
    }
}

struct BelowTopBar: ViewModifier {
    @Environment(\.topBarSpace) private var space

    func body(content: Content) -> some View {
        content.contentMargins(.top, space, for: .scrollContent)
    }
}
#endif
