import AppIntents
import SwiftUI
import WidgetKit

/// Five home-screen widgets, Apple-style: long-press → 编辑小组件
/// to swap the display style. Every widget is therefore an
/// AppIntentConfiguration (iOS 17+, the widget target's floor) with
/// its own configuration intent — a StaticConfiguration widget has
/// no edit menu at all, which is why long-press used to do nothing.
/// Each is its own kind in the gallery, taps deep-link into the
/// native app (yang://…), same pale sky/mint/warm frosted glass
/// as the app. Notification widget lives in YangWidget.swift.
// MARK: - Shared bits

enum YangLink {
    /// Notify app's widget opens yangnotify://; the full
    /// app's widget keeps yang://. Decided by the widget
    /// extension's own bundle id (…notify.widget vs
    /// …workbench.widget).
    static var scheme: String {
        (Bundle.main.bundleIdentifier ?? "")
            .hasPrefix("com.yang.notify")
            ? "yangnotify" : "yang"
    }
    static func url(_ host: String) -> URL {
        URL(string: "\(scheme)://\(host)")!
    }
    static var notifications: URL { url("notifications") }
    static var home: URL { url("home") }
    static var weather: URL { url("weather") }
    static var sunset: URL { url("sunset") }
    static var server: URL { url("server") }
    static var greeting: URL { url("greeting") }
}

/// Read-only key embedded in the widget extension. Free signing
/// strips the app group, so the widget cannot read the owner's
/// device token the app mirrors there; this key only reads push
/// history and the reported location cache, it cannot write.
enum WidgetKey {
    static let token = "__WIDGET_TOKEN__"

    static func request(_ path: String) -> URLRequest {
        YangNet.request(path, token: token, timeout: 5)
    }
}

/// Location cache the app mirrors into the app group (same JSON as
/// HomeStore's own cache). Free signing may strip the group, so
/// when the group read comes up empty the widget falls back to the
/// copy the app reports to the server (POST /api/location/report,
/// owner-authorized) and reads it with the read-only key — the
/// app's location permission then covers the widgets too, instead
/// of the weather widget claiming 无权限 while the app is fine.
struct WidgetLocation {
    var lat: Double
    var lng: Double
    var place: String
    var temp: Double?
    var code: Int?

    private static func parse(_ object: [String: Any])
        -> WidgetLocation? {
        guard let lat = object["lat"] as? Double,
              let lng = object["lng"] as? Double,
              (-90...90).contains(lat),
              (-180...180).contains(lng) else { return nil }
        return WidgetLocation(
            lat: lat, lng: lng,
            place: object["place"] as? String ?? "",
            temp: object["temp"] as? Double,
            code: object["code"] as? Int)
    }

    static func load() -> WidgetLocation? {
        guard let data = UserDefaults(suiteName: "group.com.yang.workbench")?
                .data(forKey: "yang-native-location-cache"),
              let object = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any] else { return nil }
        return parse(object)
    }

    /// App group first (freshest, no network), server copy second.
    static func loadWithFallback() async -> WidgetLocation? {
        if let local = load() { return local }
        guard let data = try? await YangNet.data(
                WidgetKey.request("/api/location"), retry: false),
              let object = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              object["ok"] as? Bool == true else { return nil }
        // A month-old fix is a different city, not a fallback.
        if let at = object["at"] as? Double,
           Date().timeIntervalSince1970 - at > 30 * 86400 {
            return nil
        }
        return parse(object)
    }
}

struct WidgetHeader: View {
    let title: String
    let symbol: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(YangTheme.accent)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(YangTheme.secondary)
            Spacer(minLength: 0)
        }
    }
}

func weatherWord(_ code: Int) -> String {
    switch code {
    case 0: return "晴"
    case 1, 2: return "多云"
    case 3: return "阴"
    case 45, 48: return "雾"
    case 51...57: return "毛毛雨"
    case 61...67: return "雨"
    case 71...77, 85, 86: return "雪"
    case 80...82: return "阵雨"
    case 95...: return "雷雨"
    default: return ""
    }
}

func weatherSymbol(_ code: Int) -> String {
    switch code {
    case 0: return "sun.max.fill"
    case 1, 2: return "cloud.sun.fill"
    case 3: return "cloud.fill"
    case 45, 48: return "cloud.fog.fill"
    case 51...57: return "cloud.drizzle.fill"
    case 71...77, 85, 86: return "cloud.snow.fill"
    case 95...: return "cloud.bolt.rain.fill"
    default: return "cloud.rain.fill"
    }
}

func greetingText(_ date: Date) -> String {
    // Same boundaries as the app's greeting card; they used
    // to disagree between 05:00 and 06:00.
    switch Calendar.current.component(.hour, from: date) {
    case ..<6: return "夜深了"
    case ..<9: return "早上好"
    case ..<12: return "上午好"
    case ..<14: return "中午好"
    case ..<18: return "下午好"
    case ..<23: return "晚上好"
    default: return "夜深了"
    }
}

// MARK: - 2. 时钟 / 问候 (long-press editable)

/// Raw values are the persisted identifiers AppIntents stores for
/// the configured widget, so they stay plain ASCII case names;
/// the Chinese labels live in the display representations. (The
/// old Chinese raw values are why the chosen style never stuck.)
enum ClockStyle: String, AppEnum {
    case timeDate
    case greeting
    case bigTime

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "显示样式"
    }
    static var caseDisplayRepresentations: [ClockStyle: DisplayRepresentation] {
        [.timeDate: "时间与日期", .greeting: "问候", .bigTime: "大字时间"]
    }
}

struct ClockConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "时钟样式"
    static var description = IntentDescription("长按小组件可更换显示样式")

    @Parameter(title: "显示", default: .timeDate)
    var style: ClockStyle

    static var parameterSummary: some ParameterSummary {
        Summary("显示 \(\.$style)")
    }
}

struct ClockEntry: TimelineEntry {
    let date: Date
    let style: ClockStyle
}

struct ClockProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ClockEntry {
        ClockEntry(date: Date(), style: .timeDate)
    }

    func snapshot(for configuration: ClockConfigIntent,
                  in context: Context) async -> ClockEntry {
        ClockEntry(date: Date(), style: configuration.style)
    }

    func timeline(for configuration: ClockConfigIntent,
                  in context: Context) async -> Timeline<ClockEntry> {
        // Time text itself auto-updates; entries only carry the
        // greeting/date across hour boundaries. Pre-scheduled
        // entries don't spend the reload budget.
        // Align to hour boundaries: greeting/date flip on
        // the hour, and 10-minute offsets from an arbitrary
        // start lagged the flip by up to 10 minutes.
        let calendar = Calendar.current
        let now = Date()
        var dates = [now]
        var cursor = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        for _ in 0..<12 {
            cursor = calendar.date(byAdding: .hour, value: 1,
                                   to: cursor) ?? cursor
            dates.append(cursor)
        }
        let entries = dates.map {
            ClockEntry(date: $0, style: configuration.style)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

struct YangClockWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "YangClockWidget",
                               intent: ClockConfigIntent.self,
                               provider: ClockProvider()) { entry in
            ClockView(entry: entry)
        }
        .configurationDisplayName("YANG 时钟")
        .description("时间、日期与问候，长按可更换样式")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ClockView: View {
    var entry: ClockEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: "时间", symbol: "clock.fill")
            switch entry.style {
            case .greeting:
                Text(greetingText(entry.date))
                    .font(.system(size: family == .systemMedium ? 30 : 24,
                                  weight: .semibold))
                    .foregroundStyle(YangTheme.text)
                Text(entry.date, style: .time)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(YangTheme.secondary)
            case .bigTime:
                Text(entry.date, style: .time)
                    .font(.system(size: family == .systemMedium ? 52 : 40,
                                  weight: .semibold, design: .rounded))
                    .foregroundStyle(YangTheme.text)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            case .timeDate:
                Text(entry.date, style: .time)
                    .font(.system(size: family == .systemMedium ? 44 : 34,
                                  weight: .semibold, design: .rounded))
                    .foregroundStyle(YangTheme.text)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(entry.date.formatted(
                        .dateTime.month().day().weekday(.wide)))
                    .font(.system(size: 14))
                    .foregroundStyle(YangTheme.secondary)
            }
            if entry.style != .timeDate {
                Text(entry.date.formatted(
                        .dateTime.month().day().weekday(.wide)))
                    .font(.system(size: 13))
                    .foregroundStyle(YangTheme.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .leading)
        .widgetURL(YangLink.home)
        .widgetBackground()
    }
}

// MARK: - 3. 天气

enum WeatherStyle: String, AppEnum {
    case standard
    case bigTemperature
    case minimal

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "显示样式"
    }
    static var caseDisplayRepresentations: [WeatherStyle: DisplayRepresentation] {
        [.standard: "标准", .bigTemperature: "大字温度", .minimal: "简洁"]
    }
}

struct WeatherConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "天气样式"
    static var description = IntentDescription("长按小组件可更换显示样式")

    @Parameter(title: "显示", default: .standard)
    var style: WeatherStyle

    static var parameterSummary: some ParameterSummary {
        Summary("显示 \(\.$style)")
    }
}

struct WeatherEntry: TimelineEntry {
    let date: Date
    var style: WeatherStyle = .standard
    var place: String = ""
    var temp: Double?
    var code: Int?
    var feelsLike: Double?
    var humidity: Int?
    var rainProb: Int?
    var hourly: [(String, Double, Int)] = []
    var hi: Double?
    var lo: Double?
    /// Location known but the weather fetch failed and no
    /// cached temperature exists — different from never
    /// having synced a location.
    var failed = false
}

struct WeatherProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry {
        WeatherEntry(date: Date(), place: "上海", temp: 18, code: 1)
    }

    func snapshot(for configuration: WeatherConfigIntent,
                  in context: Context) async -> WeatherEntry {
        // The widget gallery preview must not wait on the network.
        if context.isPreview {
            var entry = placeholder(in: context)
            entry.style = configuration.style
            return entry
        }
        return await fetch(style: configuration.style)
    }

    func timeline(for configuration: WeatherConfigIntent,
                  in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await fetch(style: configuration.style)
        return Timeline(
            entries: [entry],
            policy: .after(Date().addingTimeInterval(5 * 60)))
    }

    private func fetch(style: WeatherStyle) async -> WeatherEntry {
        guard let location = await WidgetLocation.loadWithFallback()
        else {
            return WeatherEntry(date: Date(), style: style)
        }
        var entry = WeatherEntry(date: Date(), style: style,
                                 place: location.place,
                                 temp: location.temp, code: location.code)
        let url = URL(string:
            "https://api.open-meteo.com/v1/forecast?latitude=\(location.lat)&longitude=\(location.lng)"
            + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,weather_code"
            + "&hourly=temperature_2m,precipitation_probability,weather_code"
            + "&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max"
            + "&timeformat=unixtime&forecast_days=2&timezone=auto")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        if let data = try? await YangNet.data(
                request, cacheTTL: 60, retry: false),
           let object = try? JSONSerialization.jsonObject(with: data)
               as? [String: Any],
           let current = object["current"] as? [String: Any] {
            entry.temp = current["temperature_2m"] as? Double
            entry.code = current["weather_code"] as? Int
            entry.feelsLike =
                current["apparent_temperature"] as? Double
            entry.humidity =
                current["relative_humidity_2m"] as? Int
            let now = Date().timeIntervalSince1970
            if let hourly = object["hourly"]
                as? [String: Any],
               let times = hourly["time"] as? [Double],
               let temps = hourly["temperature_2m"]
                as? [Double] {
                let probs = hourly[
                    "precipitation_probability"] as? [Int]
                var rows: [(String, Double, Int)] = []
                for i in times.indices
                where times[i] >= now - 3600
                    && i < temps.count {
                    let hour = Calendar.current.component(
                        .hour, from: Date(
                            timeIntervalSince1970: times[i]))
                    rows.append(("\(hour)时", temps[i],
                                 (probs != nil
                                  && i < probs!.count)
                                 ? probs![i] : 0))
                    if rows.count >= 5 { break }
                }
                entry.hourly = rows
                entry.rainProb = rows.map(\.2).max()
            }
            if let daily = object["daily"] as? [String: Any] {
                entry.hi = (daily["temperature_2m_max"]
                    as? [Double])?.first
                entry.lo = (daily["temperature_2m_min"]
                    as? [Double])?.first
                if entry.rainProb == nil {
                    entry.rainProb = (daily[
                        "precipitation_probability_max"]
                        as? [Int])?.first
                }
            }
        } else if entry.temp == nil {
            entry.failed = true
        }
        return entry
    }
}

struct YangWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "YangWeatherWidget",
                               intent: WeatherConfigIntent.self,
                               provider: WeatherProvider()) { entry in
            WeatherView(entry: entry)
        }
        .configurationDisplayName("YANG 天气")
        .description("当前温度与天气，长按可更换样式")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WeatherView: View {
    var entry: WeatherEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        ZStack {
            WeatherFX(code: entry.code, animated: false)
            content
        }
        .widgetURL(YangLink.weather)
        .widgetBackground()
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: entry.place.isEmpty ? "天气" : entry.place,
                         symbol: "cloud.sun.fill")
            if let temp = entry.temp {
                if entry.style == .minimal {
                    HStack(spacing: 8) {
                        if let code = entry.code {
                            Image(systemName: weatherSymbol(code))
                                .font(.system(size: 22))
                                .foregroundStyle(YangTheme.accent)
                        }
                        Text("\(Int(temp.rounded()))°")
                            .font(.system(size: 30, weight: .semibold,
                                          design: .rounded))
                            .foregroundStyle(YangTheme.text)
                        if let code = entry.code {
                            Text(weatherWord(code))
                                .font(.system(size: 15))
                                .foregroundStyle(YangTheme.secondary)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(Int(temp.rounded()))°")
                            .font(.system(
                                size: entry.style == .bigTemperature
                                    ? (family == .systemMedium ? 64 : 52)
                                    : (family == .systemMedium ? 48 : 38),
                                weight: .semibold, design: .rounded))
                            .foregroundStyle(YangTheme.text)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        if let code = entry.code {
                            VStack(alignment: .leading, spacing: 2) {
                                Image(systemName: weatherSymbol(code))
                                    .font(.system(size: 20))
                                    .foregroundStyle(YangTheme.accent)
                                Text(weatherWord(code))
                                    .font(.system(size: 14))
                                    .foregroundStyle(YangTheme.secondary)
                            }
                            .padding(.top, 8)
                        }
                    }
                }
            } else {
                // No coordinates yet — not a permission verdict:
                // opening the app once syncs them to the server.
                Text(entry.failed ? "天气读取失败"
                     : "打开 YANG 同步位置")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(YangTheme.secondary)
            }
            Spacer(minLength: 0)
            if family == .systemSmall {
                detailLine
            }
        }
        if family == .systemMedium {
            // Right half: rain + hourly, never blank.
            VStack(alignment: .leading, spacing: 5) {
                detailLine
                ForEach(Array(entry.hourly.prefix(4)
                                .enumerated()),
                        id: \.offset) { _, hour in
                    HStack(spacing: 6) {
                        Text(hour.0)
                            .foregroundStyle(
                                YangTheme.secondary)
                        Spacer(minLength: 0)
                        Text("\(Int(hour.1.rounded()))°")
                            .fontWeight(.semibold)
                            .foregroundStyle(YangTheme.text)
                        Text("\(hour.2)%")
                            .foregroundStyle(
                                YangTheme.accentSky)
                            .frame(width: 36,
                                   alignment: .trailing)
                    }
                    .font(.system(size: 12))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topLeading)
    }

    @ViewBuilder
    private var detailLine: some View {
        let parts = [entry.rainProb.map { "降雨 \($0)%" },
                     entry.feelsLike.map {
                         "体感 \(Int($0.rounded()))°" },
                     entry.humidity.map { "湿度 \($0)%" },
                     (entry.hi != nil && entry.lo != nil)
                        ? "\(Int(entry.lo!.rounded()))°~\(Int(entry.hi!.rounded()))°"
                        : nil]
            .compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(YangTheme.secondary)
                .lineLimit(2)
        }
    }
}

// MARK: - 4. 日落

enum SunsetStyle: String, AppEnum {
    case standard
    case countdown
    case sunriseSunset

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "显示样式"
    }
    static var caseDisplayRepresentations: [SunsetStyle: DisplayRepresentation] {
        [.standard: "标准", .countdown: "倒计时",
         .sunriseSunset: "日出日落"]
    }
}

struct SunsetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "日落样式"
    static var description = IntentDescription("长按小组件可更换显示样式")

    @Parameter(title: "显示", default: .standard)
    var style: SunsetStyle

    static var parameterSummary: some ParameterSummary {
        Summary("显示 \(\.$style)")
    }
}

struct SunsetEntry: TimelineEntry {
    let date: Date
    var style: SunsetStyle = .standard
    var sunset: Date?
    var sunrise: Date?
    var place: String = ""
}

struct SunsetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SunsetEntry {
        SunsetEntry(date: Date(),
                    sunset: Calendar.current.date(
                        bySettingHour: 17, minute: 30, second: 0, of: Date()),
                    place: "上海")
    }

    func snapshot(for configuration: SunsetConfigIntent,
                  in context: Context) async -> SunsetEntry {
        if context.isPreview {
            var entry = placeholder(in: context)
            entry.style = configuration.style
            return entry
        }
        return await make(style: configuration.style)
    }

    func timeline(for configuration: SunsetConfigIntent,
                  in context: Context) async -> Timeline<SunsetEntry> {
        let entry = await make(style: configuration.style)
        // Refresh at sunset (countdown flips to tomorrow) or hourly.
        let next = entry.sunset.flatMap {
            $0 > Date() ? $0 : nil
        } ?? Date().addingTimeInterval(3600)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func make(style: SunsetStyle) async -> SunsetEntry {
        guard let location = await WidgetLocation.loadWithFallback()
        else {
            return SunsetEntry(date: Date(), style: style)
        }
        let times = Self.sunTimes(lat: location.lat, lng: location.lng,
                                  on: Date())
        // After today's sunset, count down to tomorrow's.
        if let sunset = times?.sunset, sunset < Date(),
           let tomorrow = Self.sunTimes(
               lat: location.lat, lng: location.lng,
               on: Date().addingTimeInterval(86400)) {
            return SunsetEntry(date: Date(), style: style,
                               sunset: tomorrow.sunset,
                               sunrise: tomorrow.sunrise,
                               place: location.place)
        }
        return SunsetEntry(date: Date(), style: style,
                           sunset: times?.sunset,
                           sunrise: times?.sunrise, place: location.place)
    }

    /// SunCalc, same math as HomeStore.sunTimes.
    static func sunTimes(lat: Double, lng: Double, on date: Date)
        -> (sunrise: Date, sunset: Date)? {
        let rad = Double.pi / 180
        let dayMs = 86400000.0
        let j1970 = 2440588.0
        let j2000 = 2451545.0
        let days = date.timeIntervalSince1970 * 1000 / dayMs
            - 0.5 + j1970 - j2000
        let lw = rad * -lng
        let phi = rad * lat
        let n = (days - 0.0009 - lw / (2 * .pi)).rounded()
        let ds = 0.0009 + lw / (2 * .pi) + n
        let m = rad * (357.5291 + 0.98560028 * ds)
        let l = m + rad * (1.9148 * sin(m) + 0.02 * sin(2 * m)
                           + 0.0003 * sin(3 * m)) + rad * 102.9372 + .pi
        let e = rad * 23.4397
        let dec = asin(sin(e) * sin(l))
        let cosW = (sin(-0.833 * rad) - sin(phi) * sin(dec))
            / (cos(phi) * cos(dec))
        let w = acos(min(1, max(-1, cosW)))
        let a = 0.0009 + (w + lw) / (2 * .pi) + n
        let jNoon = j2000 + ds + 0.0053 * sin(m) - 0.0069 * sin(2 * l)
        let jSet = j2000 + a + 0.0053 * sin(m) - 0.0069 * sin(2 * l)
        let jRise = jNoon - (jSet - jNoon)
        func toDate(_ j: Double) -> Date {
            Date(timeIntervalSince1970: (j + 0.5 - j1970) * dayMs / 1000)
        }
        return (toDate(jRise), toDate(jSet))
    }
}

struct YangSunsetWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "YangSunsetWidget",
                               intent: SunsetConfigIntent.self,
                               provider: SunsetProvider()) { entry in
            SunsetView(entry: entry)
        }
        .configurationDisplayName("YANG 日落")
        .description("日落时间与倒计时，长按可更换样式")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SunsetView: View {
    var entry: SunsetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: entry.place.isEmpty ? "日落" : entry.place,
                         symbol: "sunset.fill")
            if let sunset = entry.sunset {
                if entry.style == .countdown {
                    // Relative style localizes ("2小时后") and ticks
                    // on its own between timeline reloads.
                    Text(sunset, style: .relative)
                        .font(.system(
                            size: family == .systemMedium ? 36 : 28,
                            weight: .semibold, design: .rounded))
                        .foregroundStyle(YangTheme.text)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(sunset, style: .time)
                        .font(.system(size: 15))
                        .foregroundStyle(YangTheme.secondary)
                } else {
                    Text(sunset, style: .time)
                        .font(.system(size: family == .systemMedium ? 44 : 34,
                                      weight: .semibold, design: .rounded))
                        .foregroundStyle(YangTheme.text)
                    Text(sunset, style: .relative)
                        .font(.system(size: 14))
                        .foregroundStyle(YangTheme.secondary)
                }
                if (family == .systemMedium
                        || entry.style == .sunriseSunset),
                   let sunrise = entry.sunrise {
                    HStack(spacing: 4) {
                        Image(systemName: "sunrise.fill")
                            .foregroundStyle(YangTheme.accent)
                        Text("日出")
                        Text(sunrise, style: .time)
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(YangTheme.secondary)
                }
            } else {
                Text("打开 YANG 同步位置")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(YangTheme.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .leading)
        .widgetURL(YangLink.sunset)
        .widgetBackground()
    }
}

// MARK: - 5. 服务器

enum ServerStyle: String, AppEnum {
    case standard
    case metrics
    case minimal

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "显示样式"
    }
    static var caseDisplayRepresentations: [ServerStyle: DisplayRepresentation] {
        [.standard: "标准", .metrics: "用量", .minimal: "简洁"]
    }
}

struct ServerConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "服务器样式"
    static var description = IntentDescription("长按小组件可更换显示样式")

    @Parameter(title: "显示", default: .standard)
    var style: ServerStyle

    static var parameterSummary: some ParameterSummary {
        Summary("显示 \(\.$style)")
    }
}

struct ServerEntry: TimelineEntry {
    let date: Date
    var style: ServerStyle = .standard
    var online: Bool?
    var cpu: Double?
    var memory: Double?
    var disk: Double?
    var uptime: Int?
    var load: Double?
    var rxBps: Double?
    var txBps: Double?
}

struct ServerProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ServerEntry {
        ServerEntry(date: Date(), online: true, cpu: 8, memory: 26,
                    disk: 19, uptime: 86400)
    }

    func snapshot(for configuration: ServerConfigIntent,
                  in context: Context) async -> ServerEntry {
        if context.isPreview {
            var entry = placeholder(in: context)
            entry.style = configuration.style
            return entry
        }
        return await fetch(style: configuration.style)
    }

    func timeline(for configuration: ServerConfigIntent,
                  in context: Context) async -> Timeline<ServerEntry> {
        let entry = await fetch(style: configuration.style)
        return Timeline(
            entries: [entry],
            policy: .after(Date().addingTimeInterval(5 * 60)))
    }

    private func fetch(style: ServerStyle) async -> ServerEntry {
        let request = YangNet.request("/api/capsule",
                                      timeout: 5)
        // online stays nil on fetch failure: a widget that
        // cannot reach the server has not proven it offline.
        var entry = ServerEntry(date: Date(), style: style)
        if let data = try? await YangNet.data(
                request, cacheTTL: 60, retry: false),
           let object = try? JSONSerialization.jsonObject(with: data)
               as? [String: Any],
           let server = object["server"] as? [String: Any] {
            entry.online = server["online"] as? Bool ?? true
            entry.cpu = server["cpu_percent"] as? Double
            entry.memory = server["memory_used_percent"] as? Double
            entry.disk = server["disk_used_percent"] as? Double
            entry.uptime = server["uptime_seconds"] as? Int
            entry.load = server["load1"] as? Double
            if let network = object["network"]
                as? [String: Any] {
                entry.rxBps = network["rx_bps"] as? Double
                entry.txBps = network["tx_bps"] as? Double
            }
        }
        return entry
    }
}

struct YangServerWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "YangServerWidget",
                               intent: ServerConfigIntent.self,
                               provider: ServerProvider()) { entry in
            ServerView(entry: entry)
        }
        .configurationDisplayName("YANG 服务器")
        .description("服务器在线状态与用量，长按可更换样式")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ServerView: View {
    var entry: ServerEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(title: "服务器", symbol: "server.rack")
            HStack(spacing: 8) {
                Circle()
                    .fill(entry.online == true
                          ? YangTheme.accent
                          : YangTheme.secondary.opacity(0.5))
                    .frame(width: 9, height: 9)
                Text(entry.online == true ? "在线"
                     : entry.online == false ? "离线" : "读取失败")
                    .font(.system(size: family == .systemMedium ? 26 : 22,
                                  weight: .semibold))
                    .foregroundStyle(YangTheme.text)
                if let uptime = entry.uptime, entry.online == true {
                    Text("运行 \(uptime / 86400) 天")
                        .font(.system(size: 12))
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            if entry.online == true {
                // Metrics in every size; medium adds bars +
                // rates so the right half is never blank.
                if family == .systemMedium {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading,
                               spacing: 7) {
                            metricBar("CPU", entry.cpu)
                            metricBar("内存", entry.memory)
                            metricBar("磁盘", entry.disk)
                        }
                        .frame(maxWidth: .infinity)
                        VStack(alignment: .leading,
                               spacing: 5) {
                            rateLine("↓ 下载", entry.rxBps)
                            rateLine("↑ 上传", entry.txBps)
                            rateLine("负载", nil,
                                     text: entry.load.map {
                                         String(format: "%.2f",
                                                $0) })
                            Spacer(minLength: 0)
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        metric("CPU", entry.cpu)
                        metric("内存", entry.memory)
                        metric("磁盘", entry.disk)
                    }
                }
            } else {
                Text(entry.online == false
                     ? "服务器离线，点按打开 YANG"
                     : "暂时读不到状态，点按重试")
                    .font(.system(size: 13))
                    .foregroundStyle(YangTheme.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topLeading)
        .widgetURL(YangLink.server)
        .widgetBackground()
    }

    private func metricBar(_ label: String,
                           _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.system(size: 11))
                    .foregroundStyle(YangTheme.secondary)
                Spacer(minLength: 0)
                Text(value.map { "\(Int($0.rounded()))%" }
                     ?? "—")
                    .font(.system(size: 12,
                                  weight: .semibold))
                    .foregroundStyle(YangTheme.text)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(
                        YangTheme.secondary.opacity(0.22))
                    Capsule().fill(YangTheme.accent)
                        .frame(width: geo.size.width
                            * min(1, max(0,
                                (value ?? 0) / 100)))
                }
            }
            .frame(height: 4)
        }
    }

    private func rateLine(_ label: String,
                          _ bps: Double?,
                          text: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 11))
                .foregroundStyle(YangTheme.secondary)
            Spacer(minLength: 0)
            Text(text ?? bps.map {
                    Self.rateText($0) } ?? "—")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(YangTheme.text)
                .monospacedDigit()
        }
    }

    static func rateText(_ bps: Double) -> String {
        let units = ["B", "KB", "MB", "GB"]
        var value = bps
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        return String(format: "%.1f %@/s", value, units[unit])
    }

    private func metric(_ label: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.system(size: family == .systemMedium ? 16 : 14,
                              weight: .semibold))
                .foregroundStyle(YangTheme.text)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(YangTheme.secondary)
        }
    }
}

// MARK: - 时间天气 (home greeting card widget)

struct GreetingEntry: TimelineEntry {
    let date: Date
    var place: String = ""
    var temp: Double?
    var code: Int?
    var rainProb: Int?
    var feelsLike: Double?
    var hi: Double?
    var lo: Double?
}

struct GreetingProvider: TimelineProvider {
    func placeholder(in context: Context) -> GreetingEntry {
        GreetingEntry(date: Date(), place: "上海", temp: 18, code: 1)
    }
    func getSnapshot(in context: Context,
                     completion: @escaping (GreetingEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await fetch()) }
    }
    func getTimeline(in context: Context,
                     completion: @escaping (Timeline<GreetingEntry>) -> Void) {
        Task {
            let entry = await fetch()
            completion(Timeline(entries: [entry],
                policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
    private func fetch() async -> GreetingEntry {
        guard let loc = await WidgetLocation.loadWithFallback() else {
            return GreetingEntry(date: Date())
        }
        var entry = GreetingEntry(date: Date(), place: loc.place,
                                  temp: loc.temp, code: loc.code)
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(loc.lat)&longitude=\(loc.lng)&current=temperature_2m,apparent_temperature,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&forecast_days=1&timezone=auto")!
        var req = URLRequest(url: url); req.timeoutInterval = 5
        if let data = try? await YangNet.data(req, retry: false),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cur = obj["current"] as? [String: Any] {
            entry.temp = cur["temperature_2m"] as? Double
            entry.code = cur["weather_code"] as? Int
            entry.feelsLike =
                cur["apparent_temperature"] as? Double
            if let daily = obj["daily"] as? [String: Any] {
                entry.hi = (daily["temperature_2m_max"]
                    as? [Double])?.first
                entry.lo = (daily["temperature_2m_min"]
                    as? [Double])?.first
                entry.rainProb = (daily[
                    "precipitation_probability_max"]
                    as? [Int])?.first
            }
        }
        return entry
    }
}

struct YangGreetingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "YangGreetingWidget",
                            provider: GreetingProvider()) { entry in
            GreetingWidgetView(entry: entry)
        }
        .configurationDisplayName("YANG 时间天气")
        .description("首页时间天气卡：问候、时间、日期与天气")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryRectangular])
    }
}

struct GreetingWidgetView: View {
    var entry: GreetingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryRectangular {
            // Lock-screen rectangle is ~160x76: the home-screen
            // layout (34pt time + padding) was occluded there.
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(greetingText(entry.date))
                        .font(.system(size: 13, weight: .semibold))
                        .widgetAccentable()
                    Text(entry.date, style: .time)
                        .font(.system(size: 13, weight: .semibold))
                }
                Text(statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(YangLink.greeting)
            .widgetBackground(accessory: true)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(title: greetingText(entry.date),
                             symbol: "clock.fill")
                Text(entry.date, style: .time)
                    .font(.system(
                        size: family == .systemMedium ? 42 : 34,
                        weight: .semibold, design: .rounded))
                    .foregroundStyle(YangTheme.text)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(entry.date.formatted(
                        .dateTime.month().day().weekday(.wide)))
                    .font(.system(size: 13))
                    .foregroundStyle(YangTheme.secondary)
                HStack(spacing: 6) {
                    if let temp = entry.temp {
                        if let code = entry.code {
                            Image(systemName: weatherSymbol(code))
                                .foregroundStyle(YangTheme.accent)
                            Text("\(Int(temp.rounded()))° \(weatherWord(code))")
                        } else {
                            Text("\(Int(temp.rounded()))°")
                        }
                        if !entry.place.isEmpty {
                            Text(entry.place).lineLimit(1)
                        }
                    } else {
                        Image(systemName: "location.slash")
                            .foregroundStyle(YangTheme.secondary)
                        Text("打开 YANG 同步位置")
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(YangTheme.secondary)
                if family == .systemMedium {
                    // Fill the right half with the day's
                    // weather detail instead of blank glass.
                    HStack(spacing: 10) {
                        if let rain = entry.rainProb {
                            Label("降雨 \(rain)%",
                                  systemImage: "cloud.rain.fill")
                        }
                        if let feels = entry.feelsLike {
                            Label("体感 \(Int(feels.rounded()))°",
                                  systemImage: "thermometer.medium")
                        }
                        if let hi = entry.hi,
                           let lo = entry.lo {
                            Label("\(Int(lo.rounded()))°~\(Int(hi.rounded()))°",
                                  systemImage: "arrow.up.arrow.down")
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(YangTheme.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .topLeading)
            .background {
                WeatherFX(code: entry.code, animated: false)
            }
            .widgetURL(YangLink.greeting)
            .widgetBackground()
        }
    }

    private var statusText: String {
        var parts: [String] = []
        if let temp = entry.temp {
            parts.append(entry.code.map {
                "\(Int(temp.rounded()))° \(weatherWord($0))"
            } ?? "\(Int(temp.rounded()))°")
        }
        if !entry.place.isEmpty { parts.append(entry.place) }
        return parts.isEmpty ? "打开 YANG 同步位置"
            : parts.joined(separator: " · ")
    }
}
