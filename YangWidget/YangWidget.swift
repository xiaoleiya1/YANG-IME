import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Desktop widget mirroring the workbench notification card: same
/// data, same sky/mint/warm glass language, avatar rows like the web.
struct NotifyItem: Identifiable {
    // Stable server id (not a fresh UUID per fetch) so WidgetKit can
    // diff entries instead of treating every row as new.
    let id: String
    let title: String
    let body: String
    let icon: String?
    // Icon bytes prefetched by the provider: AsyncImage inside a
    // widget often snapshots before the download finishes and
    // leaves the placeholder up.
    var iconData: Data?
    let at: Int
}

struct NotifyEntry: TimelineEntry {
    let date: Date
    var style: NotifyStyle = .list
    let items: [NotifyItem]
    // Total records on the server; `items` is capped for display,
    // so the header count must not be derived from it.
    var total: Int = 0
    /// Fetch failed: empty must read 读取失败, not 暂无通知.
    var failed = false
}

/// Long-press → 编辑小组件 styles. Raw values are the persisted
/// identifiers, so they stay plain ASCII; labels are Chinese.
enum NotifyStyle: String, AppEnum {
    case list
    case compact
    case latest

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "显示样式"
    }
    static var caseDisplayRepresentations: [NotifyStyle: DisplayRepresentation] {
        [.list: "列表", .compact: "紧凑", .latest: "最新一条"]
    }
}

struct NotifyConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "通知样式"
    static var description = IntentDescription("长按小组件可更换显示样式")

    @Parameter(title: "显示", default: .list)
    var style: NotifyStyle

    static var parameterSummary: some ParameterSummary {
        Summary("显示 \(\.$style)")
    }
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NotifyEntry {
        NotifyEntry(date: Date(), items: [
            NotifyItem(id: "placeholder", title: "YANG", body: "通知记录",
                       icon: nil, at: 0)
        ], total: 1)
    }

    func snapshot(for configuration: NotifyConfigIntent,
                  in context: Context) async -> NotifyEntry {
        // The widget gallery preview must not wait on the network.
        if context.isPreview {
            var entry = placeholder(in: context)
            entry.style = configuration.style
            return entry
        }
        return await fetch(style: configuration.style)
    }

    func timeline(for configuration: NotifyConfigIntent,
                  in context: Context) async -> Timeline<NotifyEntry> {
        let entry = await fetch(style: configuration.style)
        let now = Date()
        let entries = (0..<5).map { offset in
            NotifyEntry(
                date: now.addingTimeInterval(Double(offset) * 60),
                style: entry.style,
                items: entry.items, total: entry.total,
                failed: entry.failed)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func fetch(style: NotifyStyle) async -> NotifyEntry {
        await withCheckedContinuation { continuation in
            fetch(style: style) { continuation.resume(returning: $0) }
        }
    }

    private func fetch(style: NotifyStyle,
                       completion: @escaping (NotifyEntry) -> Void) {
        // App-group owner token when signing kept the group, else
        // the embedded read-only widget key.
        let token = UserDefaults(suiteName: "group.com.yang.workbench")?
            .string(forKey: "yang-device-token") ?? WidgetKey.token
        let request = YangNet.request("/api/push/history",
                                      token: token, timeout: 4)
        YangNet.session.dataTask(with: request) { data, response, _ in
            var items: [NotifyItem] = []
            var total = 0
            var failed = true
            if let data,
               (response as? HTTPURLResponse)?.statusCode == 200,
               let object = try? JSONSerialization.jsonObject(with: data)
                   as? [String: Any],
               let list = object["items"] as? [[String: Any]] {
                failed = false
                total = list.count
                items = list.prefix(8).map { item in
                    // Avatar wins over app icon, but both may be "":
                    // `avatar ?? icon` picked the empty avatar and
                    // dropped the icon, so rows lost their image.
                    let avatar = item["avatar"] as? String ?? ""
                    let icon = item["icon"] as? String ?? ""
                    let chosen = avatar.isEmpty ? icon : avatar
                    return NotifyItem(
                        id: item["id"] as? String
                            ?? "\(item["at"] as? Int ?? 0)-\(item["title"] as? String ?? "")",
                        title: item["title"] as? String ?? "",
                        body: item["body"] as? String ?? "",
                        icon: chosen.isEmpty ? nil : chosen,
                        at: item["at"] as? Int ?? 0)
                }
            }
            Self.prefetchIcons(for: items) { withIcons in
                completion(NotifyEntry(date: Date(), style: style,
                                       items: withIcons, total: total,
                                       failed: failed))
            }
        }.resume()
    }

    /// Download icon bytes for the rows that can be shown (max 6),
    /// in parallel, so the timeline snapshot already contains them.
    private static func prefetchIcons(
        for items: [NotifyItem],
        completion: @escaping ([NotifyItem]) -> Void
    ) {
        var result = items
        let group = DispatchGroup()
        let lock = NSLock()
        for (index, item) in items.prefix(3).enumerated() {
            guard let icon = item.icon, let url = URL(string: icon),
                  url.scheme == "https" || url.scheme == "http" else {
                continue
            }
            group.enter()
            var request = URLRequest(url: url)
            request.timeoutInterval = 3
            YangNet.session.dataTask(with: request) { data, response, _ in
                defer { group.leave() }
                guard let data, data.count <= 512 * 1024,
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      UIImage(data: data) != nil else { return }
                lock.lock()
                result[index].iconData = data
                lock.unlock()
            }.resume()
        }
        group.notify(queue: .global()) { completion(result) }
    }
}

struct YangWidgetView: View {
    var entry: NotifyEntry
    @Environment(\.widgetFamily) private var family

    // Row height is ~44pt with the compact padding below. The old
    // limits (3 medium / 7 large at ~50pt rows) overflowed both
    // widget sizes and clipped the last row.
    private var limit: Int {
        if entry.style == .latest { return 1 }
        switch family {
        case .systemSmall, .accessoryCircular: return 1
        case .systemMedium:
            return 3
        case .accessoryRectangular:
            return entry.style == .compact ? 3 : 2
        case .systemExtraLarge: return 8
        default: return entry.style == .compact ? 8 : 6
        }
    }

    var body: some View {
        // Lock-screen families get the system accessory treatment:
        // the full gradient + glass rows render as an opaque blob
        // there and overflow the tiny frame.
        switch family {
        case .accessoryCircular:
            accessoryCircular.widgetBackground(accessory: true)
        case .accessoryRectangular:
            accessoryRectangular.widgetBackground(accessory: true)
        default:
            content.widgetBackground()
        }
    }

    private var accessoryCircular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text("Y")
                    .font(.system(size: 17, weight: .bold))
                Text(entry.total > 99 ? "99+" : "\(entry.total)")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .widgetURL(YangLink.notifications)
    }

    private var accessoryRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("通知 \(entry.total) 条")
                .font(.system(size: 13, weight: .semibold))
                .widgetAccentable()
            if let first = entry.items.first {
                Text(first.title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                if !first.body.isEmpty {
                    Text(first.body)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text(entry.failed ? "读取失败" : "暂无通知")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(YangLink.notifications)
    }

    private var content: some View {
        ZStack {
            // Tap opens the app straight into the expanded
            // notification card.
            Color.clear.widgetURL(
                YangLink.notifications)
            // No in-view gradient: the glass wash lives in
            // containerBackground (see widgetBackground), so it
            // fills the widget's rounded corners edge to edge.
            VStack(alignment: .leading,
                   spacing: entry.style == .compact ? 4 : 8) {
                // Same header as the other four widgets:
                // small icon + label, count as plain text.
                HStack(spacing: 6) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(YangTheme.accent)
                    Text("通知")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(YangTheme.secondary)
                    Spacer()
                    if entry.total > 0 {
                        Text("\(entry.total)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(YangTheme.secondary)
                            .monospacedDigit()
                    }
                }
                if entry.items.isEmpty {
                    Text(entry.failed ? "读取失败" : "暂无通知")
                        .font(.subheadline)
                        .foregroundStyle(YangTheme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .widgetGlassCard()
                }
                ForEach(entry.items.prefix(limit)) { item in
                    row(item)
                }
                if family != .systemSmall {
                    Spacer(minLength: 0)
                    Text(entry.failed
                         ? "读取失败 · 点按打开 YANG"
                         : "共 \(entry.total) 条 · 点按查看全部")
                        .font(.system(size: 11))
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            .padding(14)
        }
    }

    private func row(_ item: NotifyItem) -> some View {
        // Titles arrive as "软件 · 标题"; split like the homepage
        // card so the app name stays readable when space is tight.
        let parts = item.title.components(separatedBy: " · ")
        let app = parts.first ?? item.title
        let rest = parts.dropFirst().joined(separator: " · ")
        let message = [rest, item.body]
            .filter { !$0.isEmpty }
            .joined(separator: "：")
        let compact = entry.style == .compact
        return HStack(spacing: 10) {
            icon(item, app: app)
            VStack(alignment: .leading, spacing: 1) {
                Text(app)
                    .font(.system(size: compact ? 12.5 : 13.5,
                                  weight: .semibold))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                if !message.isEmpty {
                    Text(message)
                        .font(.system(size: compact ? 11.5 : 12.5))
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if item.at > 0 {
                Text(timeText(item.at))
                    .font(.system(size: 11))
                    .foregroundStyle(YangTheme.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, compact ? 3 : 6)
        .widgetGlassCard()
    }

    @ViewBuilder
    private func icon(_ item: NotifyItem, app: String) -> some View {
        let side: CGFloat = entry.style == .compact ? 26 : 32
        if let data = item.iconData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            // Prefetch missed: letter fallback, not AsyncImage
            // (widgets snapshot before it loads). Letter uses
            // the background token so it stays visible when
            // the text token flips near-white in dark mode.
            RoundedRectangle(cornerRadius: 10)
                .fill(YangTheme.text)
                .frame(width: side, height: side)
                .overlay(
                    Text(String(app.prefix(1)))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(YangTheme.background))
        }
    }

    private func timeText(_ at: Int) -> String {
        let date = Date(timeIntervalSince1970: Double(at))
        if Calendar.current.isDateInToday(date) {
            return date.formatted(.dateTime.hour().minute())
        }
        return date.formatted(.dateTime.month().day())
    }
}

/// Glass-feeling widget backdrop: sky -> mint -> warm gradient with
/// hazy aurora blobs, mirroring YangBackground at widget scale.
/// Lives in containerBackground so it reaches the widget's
/// rounded corners; the translucent rows float on top of it.
struct WidgetGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [YangTheme.background, YangTheme.backgroundMid,
                         YangTheme.backgroundEnd],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            // Soft top light, like a glass edge catching the
            // sun. Light mode only: in dark it read as a
            // gray wash over the top half.
            if colorScheme == .light {
                LinearGradient(
                    colors: [Color.white.opacity(0.20), Color.clear],
                    startPoint: .top, endPoint: .center)
            }
        }
    }
}

extension View {
    /// iOS 17+ widgets need containerBackground or the system puts
    /// its own background and content margins around the view,
    /// breaking the edge-to-edge sky/mint/warm gradient. Lock-screen
    /// (accessory) families stay clear so the system vibrant
    /// treatment shows through instead of an opaque blob.
    func widgetBackground(accessory: Bool = false) -> some View {
        self
            .containerBackground(for: .widget) {
                if accessory {
                    Color.clear
                } else {
                    WidgetGlassBackground()
                }
            }
    }

    /// Flat card for widget rows, same fill as the app's cards:
    /// no glassEffect edge, no stroke, no shadow (widget content
    /// clips at the container edge, so a shadow would flatten
    /// into a gray band).
    func widgetGlassCard(radius: CGFloat = YangLayout.radiusRow) -> some View {
        // NEVER glassEffect in a widget: the iOS 26 liquid
        // glass material snapshots blank/redacted on the
        // home screen (2026-12-18). Flat fill only.
        background(
            RoundedRectangle(cornerRadius: radius,
                             style: .continuous)
                .fill(YangTheme.cardFill))
    }
}

struct YangWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "YangWidget",
                               intent: NotifyConfigIntent.self,
                               provider: Provider()) { entry in
            YangWidgetView(entry: entry)
        }
        .configurationDisplayName("YANG 通知")
        .description("通知记录")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .systemExtraLarge, .accessoryRectangular,
                            .accessoryCircular])
    }
}

/// Gallery registration: all five widgets unconditionally, each
/// with its own kind + configuration intent, so every one offers
/// 编辑小组件 on long-press. The widget target's floor is iOS 17
/// (project.yml) — long-press editing is an iOS 17 feature, and
/// the old `#available` branches in the bundle are gone.
@main
struct YangWidgetBundle: WidgetBundle {
    var body: some Widget {
        YangGreetingWidget() // 时间天气卡
        YangWidget()         // 通知卡
        YangServerWidget()   // 服务器卡
        // Re-registered: removing these kinds in 2.6 left
        // already-placed desktop widgets blank/occluded.
        YangClockWidget()
        YangWeatherWidget()
        YangSunsetWidget()
        YangLiveActivity()
    }
}
