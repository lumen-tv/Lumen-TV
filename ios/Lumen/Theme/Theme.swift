import SwiftUI

/// The same palette as the TV app (`LumenColors` in the Android code): dark, with blue
/// only for text you can tap. How it is used on Apple devices is in `DESIGN.md`.
enum LumenColors {
    static let background = Color(hex: 0x0D0F14)
    static let surface = Color(hex: 0x1E2129)

    static let glass = Color.white.opacity(0.07)
    static let glassStrong = Color.white.opacity(0.13)
    static let glassEdge = Color.white.opacity(0.10)

    static let textPrimary = Color(hex: 0xF5F5F7)
    static let textSecondary = Color(hex: 0xA1A1A6)
    static let textTertiary = Color(hex: 0x6E6E73)

    static let accent = Color(hex: 0x0A84FF)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Apple's system font in six sizes (`DESIGN.md`). iPhone and iPad use Apple's text styles, which
/// follow the reader's text size setting; the Mac's own styles are much smaller, so it gets the
/// iPhone's sizes as they are.
enum LumenFont {
    #if os(iOS)
    static let largeTitle = Font.largeTitle.weight(.bold)
    static let title = Font.title2.weight(.bold)
    static let headline = Font.headline
    static let body = Font.body
    static let callout = Font.subheadline
    static let caption = Font.footnote
    static let small = Font.caption2
    #else
    static let largeTitle = Font.system(size: 34, weight: .bold)
    static let title = Font.system(size: 22, weight: .bold)
    static let headline = Font.system(size: 17, weight: .semibold)
    static let body = Font.system(size: 17)
    static let callout = Font.system(size: 15)
    static let caption = Font.system(size: 13)
    static let small = Font.system(size: 11)
    #endif
}

/// The page background: plain, unless a channel or a film gives it colour (`DESIGN.md`).
/// (Until December 2026 every page had two glows, blue at the top and warm at the bottom.)
struct AmbientBackground: View {
    /// A channel's colour, washed down from the top (Live TV).
    var tint: Color? = nil
    /// A film or series picture (`PageBackdrop`).
    var backdrop: String? = nil
    /// The page's scroll position, which stretches and moves the picture.
    var scroll: PageScroll? = nil

    var body: some View {
        ZStack {
            LumenColors.background
            if let tint {
                LinearGradient(stops: [.init(color: tint.opacity(0.75), location: 0), .init(color: tint.opacity(0), location: 0.5)],
                               startPoint: .top, endPoint: .bottom)
            }
            if let backdrop { PageBackdrop(url: backdrop, scroll: scroll) }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.7), value: tint)
    }
}

extension View {
    /// Frosted glass, like `Modifier.glass()` on the TV: a light translucent fill and a faint edge.
    /// (On iPhone a real `.ultraThinMaterial` blur would be affordable too; the flat fill keeps
    /// both apps looking the same.)
    func glass(cornerRadius: CGFloat = 20, fill: Color = LumenColors.glass) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LumenColors.glassEdge, lineWidth: 1)
            )
    }
}

/// The white pill (Play, Add playlist): white with dark text, as focus looks on the TV.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LumenFont.headline)
            .foregroundStyle(LumenColors.background)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .background(.white, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(LumenMotion.press, value: configuration.isPressed)
            .macHoverHighlight()
    }
}

/// The grey pill for everything else.
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LumenFont.headline)
            .foregroundStyle(LumenColors.textPrimary)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .background(Color.white.opacity(configuration.isPressed ? 0.22 : 0.14), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(LumenMotion.press, value: configuration.isPressed)
            .macHoverHighlight()
    }
}

/// Apple-style motion: springs rather than plain fades.
enum LumenMotion {
    /// A finger on a card or button: it sinks quickly and springs back with a little bounce.
    static let press = Animation.spring(response: 0.28, dampingFraction: 0.62)
}

/// Buttons in the film player: sink and spring back like the rest.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.9
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(LumenMotion.press, value: configuration.isPressed)
            .macHoverHighlight()
    }
}

/// A small round glass button with an SF Symbol (search, close, back).
struct CircleGlassButton: View {
    let systemImage: String
    var label: String
    var size: CGFloat = 40
    var fill: Color = LumenColors.glass
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(LumenColors.textPrimary)
                .frame(width: size, height: size)
                .glass(cornerRadius: size / 2, fill: fill)
        }
        .buttonStyle(.plain)
        .macHoverHighlight()
        .accessibilityLabel(label)
    }
}

/// A filter pill (categories, All / Films / Series, seasons): white when chosen, glass otherwise.
struct ChipButton: View {
    let title: String
    let selected: Bool
    var large = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(LumenFont.callout.weight(.medium))
                .foregroundStyle(selected ? LumenColors.background : LumenColors.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, large ? 18 : 14)
                .padding(.vertical, large ? 10 : 8)
                .background(selected ? Color.white : Color.clear, in: Capsule())
                .glass(cornerRadius: 999, fill: selected ? .clear : LumenColors.glass)
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.18), value: selected)
        .macHoverHighlight()
    }
}

/// A thin progress bar (programme or film progress).
struct ProgressLine: View {
    let fraction: Double
    var height: CGFloat = 4
    var track: Color = .white.opacity(0.25)

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(track).overlay(alignment: .leading) {
                Capsule().fill(.white).frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: height)
    }
}

/// The time, top right on iPad and Mac. (The date went: iPadOS shows it top left, and the two
/// together ran over the Settings button on an upright iPad.)
struct ClockView: View {
    var body: some View {
        // TimelineView redraws on the minute; SwiftUI has no Compose-style ticking state for this.
        TimelineView(.everyMinute) { context in
            Text(context.date, format: .dateTime.hour().minute())
                .font(LumenFont.headline)
                .monospacedDigit()
                .foregroundStyle(LumenColors.textPrimary)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// Section title with an optional line of help next to it ("Favourites   Hold to move or remove").
struct SectionTitle: View {
    let title: String
    var hint: String?
    var tag: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(LumenFont.title).foregroundStyle(LumenColors.textPrimary)
            if let tag { QualityTag(text: tag) }
            if let hint {
                Spacer(minLength: 8)
                Text(hint).font(LumenFont.caption).foregroundStyle(LumenColors.textSecondary).lineLimit(1)
            }
        }
    }
}

extension EnvironmentValues {
    /// True on a full-width iPad window: the TV-like layout (top pill, wider grids). False on
    /// iPhone and in narrow iPad split-screen windows, which get the one-column phone layout.
    @Entry var lumenWide = false
    /// Mac: the height of the floating top pill, which tab pages leave room for.
    @Entry var topBarSpace: CGFloat = 0
    /// Mac: false for tabs kept alive behind the open one. All tabs share the window's toolbar, so
    /// a hidden tab's pushed page must take its Back button out of it.
    @Entry var tabShowing = true
}

/// Side padding: 20 on iPhone, 48 on iPad (the TV's safe area is 48 too).
extension View {
    func lumenGutter(_ wide: Bool) -> some View { padding(.horizontal, wide ? 48 : 20) }
}

extension View {
    /// iOS 26 blurs and dims scroll content under the status bar ("scroll edge effect"). Over
    /// a film's picture that shows as a band with a hard line under the clock, so it's turned off there. (`#if compiler` keeps this building on Xcode 16 too.)
    @ViewBuilder
    func hideTopScrollEdgeEffect() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
