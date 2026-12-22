import SwiftUI
import UIKit

/// Shared design tokens, unified with the download page:
/// sky #5db4f2 / #6fc2f7, mint #5fe0b8 / #4fd0a5,
/// warm yellow #f5cf5e, pale base #eef7f2, deep blue-gray
/// text #0a1d2b on a white/pale base. The raw brand colors
/// are too light for text on white (~1.5-2.3:1), so `accent`
/// is a deepened mint and `accentSky` a deepened sky for
/// foreground use; raw sky/mint/warm are fills, washes and
/// gradient stops only.
/// Compiled into both the app and the widget target (see project.yml).
///
/// Small floating controls use the native iOS 26 Liquid Glass
/// material (`glassEffect` / `GlassEffectContainer`). Large
/// content cards deliberately do NOT: `glassEffect(.regular)`
/// carries an intrinsic specular edge and drop shadow that read
/// as a gray frame on the pale base and cannot be switched
/// off (there is no shadow/border parameter), so cards are a flat
/// pale fill with no stroke and no shadow on every iOS
/// version. Deployment target stays at iOS 16.
enum YangTheme {
    private static func dynamic(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0 / 255, green: c.1 / 255,
                           blue: c.2 / 255, alpha: 1)
        })
    }

    // Raw download-page brand colors (fills/washes, not text).
    /// Sky #5db4f2; dark lifts to #6fc2f7.
    static let sky = dynamic(light: (93, 180, 242),
                             dark: (111, 194, 247))
    /// Light sky #6fc2f7.
    static let skyLight = dynamic(light: (111, 194, 247),
                                  dark: (111, 194, 247))
    /// Mint #5fe0b8.
    static let mint = dynamic(light: (95, 224, 184),
                              dark: (95, 224, 184))
    /// Deep mint fill #4fd0a5.
    static let mintStrong = dynamic(light: (79, 208, 165),
                                    dark: (79, 208, 165))
    /// Warm yellow #f5cf5e.
    static let warm = dynamic(light: (245, 207, 94),
                              dark: (245, 207, 94))
    /// Pale base #eef7f2; dark is the #0a1d2b family.
    static let pale = dynamic(light: (238, 247, 242),
                              dark: (10, 29, 43))

    /// Background gradient stops, sky -> mint -> warm, kept
    /// pale in light mode so deep text stays readable:
    /// #e3f1fc / #0a1d2b, then #eef7f2, then #fbf0cd.
    static let background = dynamic(light: (205, 232, 252),
                                    dark: (10, 29, 43))
    static let backgroundMid = dynamic(light: (214, 246, 232),
                                       dark: (13, 42, 51))
    static let backgroundEnd = dynamic(light: (253, 238, 190),
                                       dark: (30, 36, 28))
    /// Deep blue-gray text #0a1d2b / #e8f4f8.
    static let text = dynamic(light: (10, 29, 43),
                              dark: (232, 244, 248))
    /// Cold gray-blue secondary #5c7080 (~5.1:1 on white) /
    /// #9ab2c2.
    static let secondary = dynamic(light: (92, 112, 128),
                                   dark: (154, 178, 194))
    /// Flat card fill: pale #eef7f2 / #122a3a. Just enough
    /// tint to separate a card from the gradient base with no
    /// border and no shadow (see the note on `glassCard`).
    static let cardFill = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor.white.withAlphaComponent(0.42)
    })
    /// Hairline color, dividers only — never a card outline.
    static let divider = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor(red: 92 / 255, green: 112 / 255,
                      blue: 128 / 255, alpha: 0.18)
    })
    /// Readable deep mint accent #0e7a5f (~5.3:1 on white,
    /// deepened from #4fd0a5); dark mode uses raw mint
    /// #5fe0b8, which is readable on the dark base.
    static let accent = dynamic(light: (14, 122, 95),
                                dark: (95, 224, 184))
    /// Readable deep sky #1573b8 (~5.0:1 on white, deepened
    /// from #5db4f2) for links/browser chrome; dark #6fc2f7.
    static let accentSky = dynamic(light: (21, 115, 184),
                                   dark: (111, 194, 247))
    /// Foreground on an `accent` fill: white on the deep
    /// mint, deep blue-gray on the bright dark-mode mint.
    static let onAccent = dynamic(light: (255, 255, 255),
                                  dark: (10, 29, 43))
    /// Mint wash behind the glass; Liquid Glass refracts it.
    static let aurora = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 95 / 255, green: 224 / 255,
                      blue: 184 / 255, alpha: 0.14)
            : UIColor(red: 95 / 255, green: 224 / 255,
                      blue: 184 / 255, alpha: 0.38)
    })
    /// Sky wash, paired with `aurora` in the backdrop.
    static let auroraSky = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 111 / 255, green: 194 / 255,
                      blue: 247 / 255, alpha: 0.14)
            : UIColor(red: 111 / 255, green: 194 / 255,
                      blue: 247 / 255, alpha: 0.42)
    })
    /// Warm-yellow wash, paired with `aurora` in the backdrop.
    static let auroraWarm = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 245 / 255, green: 207 / 255,
                      blue: 94 / 255, alpha: 0.10)
            : UIColor(red: 245 / 255, green: 207 / 255,
                      blue: 94 / 255, alpha: 0.34)
    })
    /// Light sky tint fed into the native glass material.
    static let glassTint = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 95 / 255, green: 224 / 255,
                      blue: 184 / 255, alpha: 0.12)
            : UIColor(red: 111 / 255, green: 194 / 255,
                      blue: 247 / 255, alpha: 0.16)
    })
}

/// Day/night preference, switched from the home header capsule
/// only (there is deliberately no row for it in settings).
/// Persisted under `storageKey`; `auto` follows the system.
enum YangThemeMode: String, CaseIterable {
    case auto, light, dark

    static let storageKey = "yang-theme"

    /// nil = follow the system appearance.
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    /// For UIKit surfaces SwiftUI's scheme cannot reach
    /// (Safari sheet, share sheet).
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .auto: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    var label: String {
        switch self {
        case .auto: return "自动"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    /// Tap cycle in the home header: 自动 → 浅色 → 深色 → 自动.
    var next: YangThemeMode {
        switch self {
        case .auto: return .light
        case .light: return .dark
        case .dark: return .auto
        }
    }
}

/// Applies the stored day/night preference. ContentView puts
/// it on the whole shell; sheets re-apply it because a sheet
/// doesn't reliably inherit the presenter's color scheme.
struct YangThemeScheme: ViewModifier {
    @AppStorage(YangThemeMode.storageKey)
    private var themeModeRaw = YangThemeMode.auto.rawValue

    func body(content: Content) -> some View {
        content.preferredColorScheme(
            (YangThemeMode(rawValue: themeModeRaw) ?? .auto)
                .colorScheme)
    }
}

extension View {
    func yangThemeScheme() -> some View {
        modifier(YangThemeScheme())
    }
}

/// Full-screen backdrop: sky -> mint -> warm gradient +
/// soft aurora blobs.
/// Liquid Glass needs something behind it to refract; keep this
/// behind every screen instead of a flat background color.
struct YangBackground: View {
    // 5.2 perf: the aurora blobs used to be three huge
    // `.blur(radius: 70-80)` circles behind every screen —
    // a full-screen offscreen blur pass re-rendered on
    // every scroll frame and page transition, under every
    // glass card. Radial gradients paint the same soft
    // wash for a fraction of the GPU cost.
    var body: some View {
        // CRITICAL layout rule: the blobs are 500-620pt
        // circles. In a plain ZStack they set the stack's
        // intrinsic size, so every page that put
        // YangBackground() in a ZStack became ~620pt wide,
        // centred on a ~400pt screen and cropped on BOTH
        // sides (the all-pages overflow). GeometryReader
        // pins this view to exactly the proposed size and
        // the blobs are clipped inside it — the backdrop
        // can never widen its parent again.
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [YangTheme.background,
                             YangTheme.backgroundMid,
                             YangTheme.backgroundEnd],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing)
                blob(YangTheme.auroraSky, size: 620)
                    .offset(x: -120, y: -260)
                blob(YangTheme.aurora.opacity(0.55), size: 560)
                    .offset(x: 140, y: 240)
                blob(YangTheme.auroraWarm.opacity(0.7),
                     size: 500)
                    .offset(x: -150, y: 320)
            }
            .frame(width: geo.size.width,
                   height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private func blob(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(
                colors: [color, color.opacity(0)],
                center: .center,
                startRadius: 0,
                endRadius: size / 2))
            .frame(width: size, height: size)
    }
}

/// Groups glass elements so they blend/morph into each other
/// (iOS 26 `GlassEffectContainer`); plain passthrough below.
struct YangGlassContainer<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// 液态玻璃卡片开关 (Settings 本机）: on = native Liquid Glass
/// card over the gradient backdrop, off = flat pale fill.
/// Default on; read via @AppStorage in the modifier below so
/// toggling re-renders every card live.
enum YangGlassCards {
    static let storageKey = "yang-liquid-glass-cards"
}

private struct YangGlassCardModifier: ViewModifier {
    // Liquid glass is always on (5.0: the settings toggle
    // was removed; a stored off value must not linger).
    private let liquidGlass = true
    var radius: CGFloat
    var interactive: Bool
    var tint: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius,
                                     style: .continuous)
        if !liquidGlass {
            content.background(
                shape.fill(YangTheme.cardFill)
                    .overlay(shape.fill(tint ?? Color.clear)))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(
                .clear
                    .tint(tint ?? YangTheme.glassTint)
                    .interactive(interactive),
                in: shape)
        } else {
            content.background(
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(YangTheme.cardFill))
                    .overlay(shape.fill(tint ?? Color.clear))
                    .overlay(
                        shape.stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.85),
                                         .white.opacity(0.25),
                                         YangTheme.sky.opacity(0.35)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing),
                            lineWidth: 1))
                    .shadow(color: YangTheme.sky.opacity(0.18),
                            radius: 18, x: 0, y: 8))
        }
    }
}

extension View {
    /// Flat card surface: pale #eef7f2 fill, no stroke, no shadow,
    /// no `glassEffect` — on iOS 26 too. The native glass edge +
    /// intrinsic shadow are exactly the gray frame the user kept
    /// seeing around the home big card and tool cards, and they
    /// cannot be disabled, so large surfaces never use it.
    /// `tint` overlays a translucent wash (selected / destructive /
    /// viewer states). `interactive` is accepted for call-site
    /// compatibility; press feedback comes from the button style.
    func glassCard(radius: CGFloat = YangLayout.radiusHero, interactive: Bool = false,
                   tint: Color? = nil) -> some View {
        modifier(YangGlassCardModifier(
            radius: radius, interactive: interactive, tint: tint))
    }

    /// Small floating control surface. iOS 26: native Liquid
    /// Glass in the `.clear` variant — far less frosting, edge
    /// contrast and shadow than `.regular` on a white base, so
    /// no gray outline. Below iOS 26: the same flat fill as
    /// cards, no stroke, no shadow.
    @ViewBuilder
    func glassCapsule(interactive: Bool = true,
                      tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(
                .clear
                    .tint(tint ?? YangTheme.glassTint)
                    .interactive(interactive),
                in: Capsule(style: .continuous))
        } else {
            background(
                Capsule(style: .continuous)
                    .fill(YangTheme.cardFill)
                    .overlay(Capsule(style: .continuous)
                        .fill(tint ?? Color.clear)))
        }
    }

    /// Identity for morphing between glass elements inside a
    /// `YangGlassContainer`; no-op below iOS 26.
    @ViewBuilder
    func yangGlassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    /// Native glass button styles on iOS 26; bordered fallback below.
    @ViewBuilder
    func yangGlassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
                    .tint(YangTheme.accent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
                .tint(YangTheme.accent)
        } else {
            buttonStyle(.bordered)
        }
    }
}


/// The one spacing / radius scale for every screen (1.6).
/// Before this each page picked its own margins (18/20/24),
/// radii (16/18/20/24/26/30) and gaps, which is exactly the
/// "almost aligned" feeling the user kept pointing at.
/// Rules: page margin 20 everywhere; gaps on a 4pt ladder
/// (4/8/12/16/24/32); three radii only — hero 28 (the home
/// big card), card 24 (grouped cards), row 20 (inner rows).
enum YangLayout {
    static let margin: CGFloat = 20
    static let gap: CGFloat = 16
    static let sectionGap: CGFloat = 24
    static let radiusHero: CGFloat = 28
    static let radiusCard: CGFloat = 24
    static let radiusRow: CGFloat = 20
    /// Vertical padding of one row inside a grouped card.
    static let rowVertical: CGFloat = 12
    /// Horizontal padding inside a grouped card.
    static let cardHorizontal: CGFloat = 16
}

/// The one motion language: page switches fade, layout changes
/// spring, small state flips ease. No per-page durations.
enum YangMotion {
    static let page = Animation.easeInOut(duration: 0.25)
    static let spring = Animation.spring(response: 0.42,
                                         dampingFraction: 0.86)
    static let quick = Animation.easeInOut(duration: 0.2)
}

/// Small section label above a grouped card — the only section
/// header style in the app (settings, remote, drive, admin).
/// One word, no subtitle: if a section needs explaining, the
/// rows themselves are wrong.
struct YangSectionTitle: View {
    var title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(YangTheme.secondary)
            .padding(.leading, 4)
    }
}

/// Hairline between rows of a grouped card, inset to the text
/// column when the rows carry an icon/avatar.
struct YangRowDivider: View {
    var inset: CGFloat = 0
    var body: some View {
        Divider()
            .overlay(YangTheme.divider)
            .padding(.leading, inset)
    }
}

extension View {
    /// Grouped-card surface: rows separated by YangRowDivider
    /// inside one flat card instead of one card per row.
    func yangGroupedCard() -> some View {
        padding(.horizontal, YangLayout.cardHorizontal)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: YangLayout.radiusCard)
    }

    /// Standard page column: 20pt margins, capped width,
    /// generous bottom breathing room.
    func yangPageColumn() -> some View {
        padding(.horizontal, YangLayout.margin)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
    }
}


/// The one YANG mark, drawn (not the old raster logo):
/// a sky -> mint -> warm glass rounded square with a bold
/// white Y, matching the download-page palette and the
/// capsule it sits in. Used in the home header; the app
/// icon keeps its own artwork.
struct YangMark: View {
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32,
                             style: .continuous)
                .fill(LinearGradient(
                    colors: [YangTheme.sky, YangTheme.mint,
                             YangTheme.warm],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.32,
                             style: .continuous)
                .fill(LinearGradient(
                    colors: [.white.opacity(0.45), .clear],
                    startPoint: .top, endPoint: .center))
            Text("Y")
                .font(.system(size: size * 0.58,
                              weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.18),
                        radius: 1, y: 0.5)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Friendly device names: model codes never reach the UI.
/// SER-AN00 is the owner's 荣耀Power2; unknown codes pass
/// through unchanged (a remark always wins over this).
enum DeviceName {
    static func pretty(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespaces)
        switch name.uppercased() {
        case "SER-AN00": return "荣耀Power2"
        default:
            if name.uppercased().contains("SER-AN00") {
                return "荣耀Power2"
            }
            return name.isEmpty ? "设备" : name
        }
    }
}

/// Living weather backdrop for the greeting card / weather
/// sheet: rain streaks fall, snow drifts, the sun breathes,
/// clouds slide. Deterministic pseudo-random layout (no
/// per-frame allocation), clipped by the card. In widgets
/// pass `animated: false` for a static snapshot version.
struct WeatherFX: View {
    var code: Int?
    var animated = true

    /// Reduce Motion / Low Power: static snapshot only.
    private static var motionAllowed: Bool {
        !UIAccessibility.isReduceMotionEnabled
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private var kind: String {
        switch code ?? -1 {
        case 0: return "sun"
        case 51...67, 80...82, 95...: return "rain"
        case 71...77, 85, 86: return "snow"
        case 1, 2, 3, 45, 48: return "cloud"
        default: return "none"
        }
    }

    var body: some View {
        Group {
            if kind == "none" {
                Color.clear
            } else if animated && Self.motionAllowed {
                // 5.2 perf: rain/snow at 24fps, sun/cloud
                // drift at 10fps — the canvas is decoration,
                // 30fps full-card redraws were pure heat.
                TimelineView(.animation(
                    minimumInterval: kind == "rain"
                        || kind == "snow"
                        ? 1.0 / 24.0 : 1.0 / 10.0)) { context in
                    canvas(at: context.date
                        .timeIntervalSinceReferenceDate)
                }
            } else {
                canvas(at: 0.35)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func canvas(at time: Double) -> some View {
        Canvas { ctx, size in
            switch kind {
            case "rain":
                for i in 0..<34 {
                    let seed = Double(i) * 0.6180339887
                    let x = (seed.truncatingRemainder(
                        dividingBy: 1)) * size.width
                    let speed = 0.55 + (seed * 7)
                        .truncatingRemainder(dividingBy: 0.5)
                    let y = ((seed * 13 + time * speed)
                        .truncatingRemainder(dividingBy: 1.15)
                        - 0.075) * size.height
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(
                        x: x - 3, y: y + 13))
                    ctx.stroke(path, with: .color(
                        YangTheme.sky.opacity(0.5)),
                        lineWidth: 1.6)
                }
            case "snow":
                for i in 0..<30 {
                    let seed = Double(i) * 0.7548776662
                    let baseX = (seed.truncatingRemainder(
                        dividingBy: 1)) * size.width
                    let x = baseX + sin(time * 0.9
                        + seed * 20) * 7
                    let y = ((seed * 11 + time * 0.07)
                        .truncatingRemainder(dividingBy: 1.1)
                        - 0.05) * size.height
                    let r = 1.6 + (seed * 5)
                        .truncatingRemainder(dividingBy: 2.2)
                    ctx.fill(Path(ellipseIn: CGRect(
                        x: x - r, y: y - r,
                        width: r * 2, height: r * 2)),
                        with: .color(.white.opacity(0.75)))
                }
            case "sun":
                let pulse = 1 + sin(time * 1.4) * 0.05
                let center = CGPoint(
                    x: size.width * 0.86,
                    y: size.height * 0.22)
                for ring in 0..<3 {
                    let r = (26 + Double(ring) * 17) * pulse
                    ctx.fill(Path(ellipseIn: CGRect(
                        x: center.x - r, y: center.y - r,
                        width: r * 2, height: r * 2)),
                        with: .color(YangTheme.warm.opacity(
                            0.16 - Double(ring) * 0.045)))
                }
            default: // cloud drift
                for i in 0..<4 {
                    let seed = Double(i) * 0.37
                    let drift = ((seed + time * 0.008)
                        .truncatingRemainder(dividingBy: 1.3)
                        - 0.15) * size.width
                    let y = size.height
                        * (0.12 + Double(i) * 0.2)
                    let w = size.width * 0.34
                    ctx.fill(Path(ellipseIn: CGRect(
                        x: drift, y: y, width: w,
                        height: w * 0.32)),
                        with: .color(.white.opacity(0.20)))
                }
            }
        }
    }
}
