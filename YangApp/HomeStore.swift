import UIKit
import CoreLocation
import Foundation
import WidgetKit
import UserNotifications

/// Data layer for the native home screen. Mirrors the web homepage:
/// capsule/server state from /api/capsule, card toggles and the bell
/// from /api/settings, records from /api/push/history, weather from
/// Open-Meteo, place name from BigDataCloud, native location with a
/// cache that only refreshes after 30 minutes and only re-renders
/// weather/place when the phone moved more than 500 m.
@MainActor
final class HomeStore: ObservableObject {
    static let base = YangNet.base

    struct ServerState: Decodable, Equatable {
        var online: Bool?
        var uptimeSeconds: Int?
        var cpuPercent: Double?
        var load1: Double?
        var memoryUsedPercent: Double?
        var diskUsedPercent: Double?

        enum CodingKeys: String, CodingKey {
            case online
            case uptimeSeconds = "uptime_seconds"
            case cpuPercent = "cpu_percent"
            case load1
            case memoryUsedPercent = "memory_used_percent"
            case diskUsedPercent = "disk_used_percent"
        }
    }

    struct NetworkState: Decodable, Equatable {
        struct Interface: Decodable, Equatable {
            var state: String?
            var rxBytes: Double?
            var txBytes: Double?

            enum CodingKeys: String, CodingKey {
                case state
                case rxBytes = "rx_bytes"
                case txBytes = "tx_bytes"
            }
        }
        var online: Bool?
        var interfaces: [String: Interface]?
        var rxBps: Double?
        var txBps: Double?
        enum CodingKeys: String, CodingKey {
            case online, interfaces
            case rxBps = "rx_bps"
            case txBps = "tx_bps"
        }
    }

    struct Reminder: Decodable, Identifiable, Equatable {
        var kind: String?
        var text: String
        var priority: Int?
        var scene: String?
        var id: String { (kind ?? "") + text }
    }

    struct AndroidState: Decodable, Equatable {
        var online: Bool?
        var model: String?
        var battery: Int?
        var charging: Bool?
        var screenOn: Bool?
        var locked: Bool?
        var network: String?
        var rxBps: Double?
        var txBps: Double?
        var ageSeconds: Int?
        enum CodingKeys: String, CodingKey {
            case online, model, battery, charging, locked, network
            case screenOn = "screen_on"
            case rxBps = "rx_bps"
            case txBps = "tx_bps"
            case ageSeconds = "age_seconds"
        }
        var displayModel: String {
            DeviceName.pretty(model ?? "备用机")
        }
        var networkText: String {
            switch network {
            case "wifi": return "WiFi"
            case "cellular": return "流量"
            case "ethernet": return "有线"
            case "none": return "无网络"
            default: return "网络未知"
            }
        }
    }

    private struct CapsulePayload: Decodable {
        var server: ServerState?
        var network: NetworkState?
        var android: AndroidState?
        var reminders: [Reminder]?
    }

    struct CustomTool: Codable, Identifiable, Equatable {
        var name: String
        var description: String?
        var path: String
        var id: String { path }
    }

    private struct SettingsPayload: Decodable {
        var cards: [String: Bool]?
        var cardsOrder: [String]?
        var navColumns: Int?
        var notifications: Bool?
        var notificationsMode: String?
        var pushRules: [String: PushRule]?
        var hiddenTools: [String]?
        var toolsOrder: [String]?
        var customTools: [CustomTool]?

        enum CodingKeys: String, CodingKey {
            case cards, notifications
            case cardsOrder = "cards_order"
            case navColumns = "nav_columns"
            case notificationsMode = "notifications_mode"
            case pushRules = "push_rules"
            case hiddenTools = "hidden_tools"
            case toolsOrder = "tools_order"
            case customTools = "custom_tools"
        }
    }

    struct PushRule: Decodable, Equatable {
        var enabled: Bool?
        var channel: String?
    }

    struct NotifyItem: Decodable, Identifiable, Equatable {
        var title: String?
        var body: String?
        var icon: String?
        var avatar: String?
        var at: Double?
        var long: Bool?
        var source: String?
        var url: String?
        var id: String { "\(at ?? 0)-\(title ?? "")-\(body ?? "")" }

        /// "微信 · 张三" + body -> app 微信, message 张三：body,
        /// matching the web notification card.
        var app: String {
            let parts = (title ?? "").split(separator: "·")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.first ?? title ?? "YANG"
        }
        var message: String {
            let parts = (title ?? "").split(separator: "·")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count > 1 {
                let head = parts.dropFirst().joined(separator: " · ")
                return (body?.isEmpty == false) ? "\(head)：\(body!)" : head
            }
            return body ?? ""
        }
        var imageURL: URL? {
            let raw = (avatar?.isEmpty == false) ? avatar! : (icon ?? "")
            guard !raw.isEmpty else { return nil }
            if let url = URL(string: raw), url.scheme != nil { return url }
            return URL(string: raw, relativeTo: HomeStore.base)
        }
        var date: Date { Date(timeIntervalSince1970: at ?? 0) }
    }

    private struct HistoryPayload: Decodable { var items: [NotifyItem]? }

    struct HourPoint: Identifiable {
        var id: Double { at }
        var at: Double
        var temp: Double
        var code: Int
        var rainProb: Int?
    }
    struct DayPoint: Identifiable {
        var id: Double { at }
        var at: Double
        var hi: Double
        var lo: Double
        var code: Int
        var rainProb: Int?
    }

    struct Weather {
        var temp: Double
        var code: Int
        // Detail (Open-Meteo current/hourly/daily, 5.0).
        var feelsLike: Double?
        var humidity: Int?
        var precipitation: Double?
        var windSpeed: Double?
        var windDirection: Int?
        var pressure: Double?
        var isDay: Bool?
        var hourly: [HourPoint] = []
        var daily: [DayPoint] = []
        var sunrise: Date?
        var sunset: Date?
        /// Next-hours rain chance, for the card + widget.
        var rainProbNext: Int? {
            hourly.prefix(6).compactMap(\.rainProb).max()
        }
        var windText: String {
            guard let windSpeed else { return "" }
            let dirs = ["北", "东北", "东", "东南",
                        "南", "西南", "西", "西北"]
            let dir = windDirection.map {
                dirs[Int((Double($0) / 45).rounded()) % 8]
            } ?? ""
            return dir + "风 "
                + String(format: "%.0f", windSpeed) + " km/h"
        }
        var word: String {
            switch code {
            case 0: return "晴"
            case 1, 2: return "多云"
            case 3: return "阴"
            case 45, 48: return "雾"
            case 51...57: return "毛毛雨"
            case 61...67: return "雨"
            case 71...77: return "雪"
            case 80...82: return "阵雨"
            case 85, 86: return "阵雪"
            case 95...: return "雷雨"
            default: return ""
            }
        }
        var symbol: String {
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
    }

    @Published var server: ServerState?
    @Published var android: AndroidState?
    @Published var network: NetworkState?
    @Published var reminders: [Reminder] = []
    /// nil until the first capsule fetch lands, so launch
    /// does not flash 服务器离线 before anything is known.
    @Published var serverOnline: Bool?
    @Published var cards: [String: Bool] = [:]
    /// Server-side notification switch. Mirrored to
    /// UserDefaults on every confirmed change because the
    /// Live Activity （灵动岛） follows it and must read it
    /// synchronously outside this store (launch, resign
    /// active, background polls).
    @Published var notificationsOn: Bool = {
        UserDefaults.standard.register(
            defaults: ["yang-notifications-on": true])
        return UserDefaults.standard.bool(
            forKey: "yang-notifications-on")
    }() {
        didSet {
            guard notificationsOn != oldValue else { return }
            UserDefaults.standard.set(notificationsOn,
                                      forKey: "yang-notifications-on")
            LiveActivityManager.shared.apply()
        }
    }
    /// Notification channel: "bark" (default, lock-screen,
    /// no keep-alive / battery cost) or "yang" (server queue
    /// shown in the in-app notification list, also no
    /// keep-alive). Persisted locally so the picker shows
    /// the last choice immediately; the server setting is
    /// the dispatch truth and `fetchSettings` adopts it.
    @Published private(set) var notificationsMode: String = {
        let saved = UserDefaults.standard.string(
            forKey: "yang-notify-mode")
        return PushManager.modes.contains(saved ?? "")
            ? saved! : PushManager.defaultMode
    }() {
        didSet {
            UserDefaults.standard.set(notificationsMode,
                                      forKey: "yang-notify-mode")
        }
    }
    /// A mode POST is in flight; the picker is optimistic
    /// and rolls back if the server does not confirm.
    private var switchingNotificationsMode = false
    private var lastModeChangeAt = Date.distantPast
    @Published var pushRules: [String: PushRule] = [:]
    /// Home layout from 后台 → 首页设置: swipe-card order
    /// and nav tiles per row (2–4). Server settings are
    /// the truth; defaults match the old fixed layout.
    static let homeCardKeys = ["greeting", "notifications",
                               "server"]
    @Published var cardsOrder: [String] = HomeStore.homeCardKeys
    @Published var navColumns: Int = 2
    private var lastHomeLayoutChangeAt = Date.distantPast
    @Published var hiddenTools: [String] = []
    @Published var toolsOrder: [String] = []
    @Published var customTools: [CustomTool] = []
    @Published var history: [NotifyItem] = []
    /// Unread = records newer than the last time the
    /// notification sheet was opened. The app badge is
    /// always this number (0 clears it) — never a stale
    /// count the server or a foreground banner left behind.
    @Published private(set) var unreadCount = 0
    /// Notification sheet is on screen: fresh records
    /// landing while it is open are already being read.
    var notificationsSheetOpen = false
    /// Last history fetch failed; empty + failed reads as
    /// 读取失败 instead of a misleading 暂无通知.
    @Published var historyFailed = false
    @Published var weather: Weather?
    @Published var place = ""
    /// User-picked weather region (name + coordinate),
    /// persisted; nil = follow the phone's location.
    @Published private(set) var weatherPlaceOverride: String? =
        UserDefaults.standard.string(
            forKey: "yang-weather-place-name")
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var androidPaired: Bool?
    @Published var transient: String?

    private var syncTimer: Timer?
    private var syncTick = 0
    private var started = false
    /// Home on screen right now (set by HomeView). The 5s
    /// capsule poll only runs then; other pages get the
    /// 60s cadence, background gets nothing (5.2).
    var homeVisible = false
    /// A home card swipe is in flight (set by HomeView).
    /// A capsule payload landing mid-swipe is dropped
    /// instead of applied: every @Published assignment
    /// re-renders the whole home page, and cpu/rate jitter
    /// made that land inside swipes regularly. The 5s
    /// poll refetches right after the swipe settles.
    var homePaging = false
    private var lastWidgetReloadAt = Date.distantPast
    private var capsuleInFlight = false
    private var historyInFlight = false
    private var settingsInFlight = false
    private var transientTask: Task<Void, Never>?
    private var togglingNotifications = false
    private var locationDeniedHintShown = false
    private var lastToggleAt = Date.distantPast


    func cardEnabled(_ key: String) -> Bool { cards[key] != false }

    func start() {
        guard !started else { return }
        started = true
        // First paint from the offline cache; the network
        // refresh below replaces it when it lands.
        if history.isEmpty { loadHistoryCache() }
        refreshAll()
        startLocation()
        // ONE sync scheduler (7.0): a 5s tick drives every
        // cadence — capsule while home is visible, the slow
        // set (capsule+history+settings) every 12th tick.
        // Background: nothing. Mid-swipe: capsule payloads
        // are dropped in applyCapsule, next tick refetches.
        let timer = Timer.scheduledTimer(
            withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self,
                      UIApplication.shared.applicationState
                          == .active
                else { return }
                self.syncTick += 1
                if self.syncTick % 12 == 0 {
                    self.fetchCapsule()
                    self.fetchHistory()
                    self.fetchSettings()
                } else if self.homeVisible {
                    self.fetchCapsule()
                }
            }
        }
        timer.tolerance = 1
        syncTimer = timer
        // No presence heartbeat and no keep-alive in either
        // channel: Bark pushes to the lock screen itself,
        // YANG records wait in the server queue until the
        // app next fetches history in the foreground.
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAll()
                self?.startLocation()
            }
        }
        // Code pairing succeeded on the remote page: flip the
        // pairing state now and confirm with the server, so
        // home never keeps showing 未配对 until the next poll.
        NotificationCenter.default.addObserver(
            forName: .yangAndroidPaired,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.androidPaired != true { self.androidPaired = true }
                self.fetchDevices()
            }
        }
    }

    /// Aggregate first (one request when the server offers
    /// /api/bootstrap), per-endpoint fallback per missing
    /// section — never dependent on the new endpoint.
    func refreshAll() {
        Task {
            guard let object = await YangAPI.bootstrap() else {
                fetchCapsule(); fetchSettings()
                fetchHistory(); fetchDevices()
                return
            }
            if let section = object["capsule"],
               let payload = Self.decodeSection(
                   CapsulePayload.self, section) {
                applyCapsule(payload)
            } else { fetchCapsule() }
            if let section = object["settings"],
               let payload = Self.decodeSection(
                   SettingsPayload.self, section) {
                applySettings(payload)
            } else { fetchSettings() }
            if let section = object["history"],
               let payload = Self.decodeSection(
                   HistoryPayload.self, section) {
                applyHistory(payload)
            } else { fetchHistory() }
            if let section = object["devices"],
               let payload = Self.decodeSection(
                   DevicesPayload.self, section) {
                applyDevices(payload)
            } else { fetchDevices() }
        }
    }

    private static func decodeSection<T: Decodable>(
        _ type: T.Type, _ section: Any) -> T? {
        guard let data = try? JSONSerialization.data(
                withJSONObject: section) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private var lastTransient = ""
    private var lastTransientAt = Date.distantPast
    func showTransient(_ text: String) {
        // Dedup repeats; failures stay up longer than
        // routine confirmations.
        let now = Date()
        if text == lastTransient,
           now.timeIntervalSince(lastTransientAt) < 4 { return }
        lastTransient = text
        lastTransientAt = now
        transient = text
        transientTask?.cancel()
        let failed = text.contains("失败")
            || text.contains("未开启")
            || text.contains("已关闭，去")
        transientTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: failed ? 3_600_000_000
                                    : 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.transient = nil
        }
    }

    // MARK: - Requests

    /// All home traffic goes through YangAPI/YangNet (7.0):
    /// coalescing, retry, human errors — no private session.
    private func fetch<T: Decodable>(_ path: String,
                                     method: String = "GET",
                                     body: [String: Any]? = nil,
                                     as type: T.Type) async -> T? {
        var request = YangAPI.request(
            path, method: method, body: body, authorized: true)
        request.timeoutInterval = 10
        return try? await YangNet.decode(type, request)
    }

    /// External APIs (weather/place): same session, no token.
    private func fetch<T: Decodable>(_ request: URLRequest,
                                     as type: T.Type) async -> T? {
        try? await YangNet.decode(type, request)
    }

    func fetchCapsule() {
        guard !capsuleInFlight else { return }
        capsuleInFlight = true
        Task {
            defer { capsuleInFlight = false }
            let payload = await fetch("/api/capsule",
                                      as: CapsulePayload.self)
            applyCapsule(payload)
        }
    }

    private func applyCapsule(_ payload: CapsulePayload?) {
        guard !homePaging else { return }
        let online = payload != nil
        if serverOnline != online { serverOnline = online }
        LiveActivityManager.shared.noteServer(online: online)
        guard var payload else { return }
        // Quantize to display precision first: cpu/rate
        // jitter below what the cards can show must not
        // count as a change (uptime shows minutes).
        if var server = payload.server {
            server.cpuPercent = server.cpuPercent?.rounded()
            server.memoryUsedPercent =
                server.memoryUsedPercent?.rounded()
            server.diskUsedPercent =
                server.diskUsedPercent?.rounded()
            server.load1 = server.load1.map {
                ($0 * 100).rounded() / 100 }
            if let up = server.uptimeSeconds {
                server.uptimeSeconds = up / 60 * 60
            }
            payload.server = server
        }
        if var android = payload.android {
            android.rxBps = android.rxBps.map {
                ($0 / 1024).rounded() * 1024 }
            android.txBps = android.txBps.map {
                ($0 / 1024).rounded() * 1024 }
            android.ageSeconds = nil
            payload.android = android
        }
        if var network = payload.network {
            network.rxBps = network.rxBps.map {
                ($0 / 1024).rounded() * 1024 }
            network.txBps = network.txBps.map {
                ($0 / 1024).rounded() * 1024 }
            // Cumulative byte counters change every
            // poll and nothing displays them; keep the
            // interface names/state only.
            network.interfaces = network.interfaces?
                .mapValues {
                    NetworkState.Interface(
                        state: $0.state,
                        rxBytes: nil, txBytes: nil)
                }
            payload.network = network
        }
        // Assign only on change: every @Published set
        // re-renders the whole home page, and cpu/rate
        // jitter alone used to do it every 5 seconds.
        var materialChange = false
        if server != payload.server {
            materialChange = server?.online
                != payload.server?.online
            server = payload.server
        }
        if network != payload.network {
            network = payload.network
        }
        if android != payload.android {
            materialChange = materialChange
                || android?.online != payload.android?.online
                || android?.battery != payload.android?.battery
            android = payload.android
        }
        let newReminders = payload.reminders ?? []
        if reminders != newReminders {
            reminders = newReminders
        }
        // Widget reloads spend a system budget and wake
        // the extension; every 5s was burning both.
        // Material change, at most every 5 minutes.
        if materialChange,
           Date().timeIntervalSince(lastWidgetReloadAt) > 300 {
            lastWidgetReloadAt = Date()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func fetchSettings() {
        guard !settingsInFlight else { return }
        settingsInFlight = true
        Task {
            defer { settingsInFlight = false }
            guard let payload = await fetch(
                    "/api/settings", as: SettingsPayload.self)
            else { return }
            applySettings(payload)
        }
    }

    private func applySettings(_ payload: SettingsPayload) {
        // cards/layout adopt below, guarded against a
        // fetch that started before a 首页设置 edit.
        // A settings fetch that started before a bell tap
        // must not flip the switch back when it lands.
        if Date().timeIntervalSince(lastToggleAt) > 10 {
            let on = payload.notifications != false
            if notificationsOn != on { notificationsOn = on }
        }
        // Adopt the server channel (dispatch truth), but
        // a fetch that started before a picker tap must
        // not flip the selection back when it lands. A
        // legacy "auto"/missing value migrates to the
        // Bark default instead of leaving the picker
        // with nothing selected.
        if let rules = payload.pushRules, pushRules != rules {
            pushRules = rules
        }
        // 8.1: only full/notify own the notification
        // channel; admin reads settings for home layout
        // and must never post the mode back.
        if YangFlavor.current.isFull
            || YangFlavor.current == .notify,
           !switchingNotificationsMode,
           Date().timeIntervalSince(lastModeChangeAt) > 10 {
            if let mode = payload.notificationsMode,
               PushManager.modes.contains(mode) {
                notificationsMode = mode
                // Rules saved under the old forced-Bark
                // build pin bark per source and would
                // override a YANG choice; re-pin them.
                if pushRules.values.contains(
                    where: { $0.channel != mode }) {
                    postNotificationsMode(mode, rollbackTo: nil)
                }
            } else if payload.notificationsMode
                        != PushManager.defaultMode {
                notificationsMode = PushManager.defaultMode
                postNotificationsMode(
                    PushManager.defaultMode, rollbackTo: nil)
            }
        }
        // A fetch that started before a 首页设置 edit
        // must not flip the layout back when it lands.
        if Date().timeIntervalSince(
            lastHomeLayoutChangeAt) > 10 {
            let newCards = payload.cards ?? [:]
            if cards != newCards { cards = newCards }
            if let order = payload.cardsOrder {
                let known = order.filter {
                    Self.homeCardKeys.contains($0) }
                let merged = known + Self.homeCardKeys.filter {
                    !known.contains($0) }
                if cardsOrder != merged { cardsOrder = merged }
            }
            if let columns = payload.navColumns {
                let clamped = min(4, max(2, columns))
                if navColumns != clamped {
                    navColumns = clamped
                }
            }
            // 网盘+相册 merged into 云空间: fold the two
            // old nav paths into /tools/cloud/ so saved
            // order/hidden choices carry over. Cloud is
            // hidden only if both old entries were.
            let rawHidden = payload.hiddenTools ?? []
            var newHidden = rawHidden.filter {
                $0 != "/tools/drive/"
                    && $0 != "/tools/album/"
                    && $0 != "/tools/cloud/" }
            if rawHidden.contains("/tools/cloud/")
                || (rawHidden.contains("/tools/drive/")
                    && rawHidden.contains("/tools/album/")) {
                newHidden.append("/tools/cloud/")
            }
            if hiddenTools != newHidden {
                hiddenTools = newHidden
            }
            var seenOrder = Set<String>()
            let newOrder = (payload.toolsOrder ?? [])
                .map { $0 == "/tools/drive/"
                    || $0 == "/tools/album/"
                    ? "/tools/cloud/" : $0 }
                .filter { seenOrder.insert($0).inserted }
            if toolsOrder != newOrder { toolsOrder = newOrder }
            let newCustom = payload.customTools ?? []
            if customTools != newCustom {
                customTools = newCustom
            }
        }
    }

    private var lastReadAt: Double {
        get { UserDefaults.standard.double(
            forKey: "yang-notify-last-read") }
        set { UserDefaults.standard.set(
            newValue, forKey: "yang-notify-last-read") }
    }

    /// Badge == unread, always. Called after every history
    /// change so the icon can never disagree with the list.
    func syncBadge() {
        let count = history.filter {
            ($0.at ?? 0) > lastReadAt }.count
        if unreadCount != count { unreadCount = count }
        if UIApplication.shared.applicationIconBadgeNumber
            != count {
            UIApplication.shared.applicationIconBadgeNumber = count
        }
    }

    /// Opening the notification sheet reads everything in
    /// it: badge clears, and only newer records re-count.
    func markNotificationsRead() {
        lastReadAt = max(lastReadAt,
                         history.map { $0.at ?? 0 }.max() ?? 0)
        syncBadge()
    }

    func fetchHistory() {
        guard !historyInFlight else { return }
        historyInFlight = true
        Task {
            defer { historyInFlight = false }
            guard let payload = await fetch(
                    "/api/push/history",
                    as: HistoryPayload.self) else {
                if !historyFailed { historyFailed = true }
                YangAPI.diag("notify_history_load_failed")
                if history.isEmpty { loadHistoryCache() }
                syncBadge()
                return
            }
            applyHistory(payload)
        }
    }

    private func applyHistory(_ payload: HistoryPayload) {
        if historyFailed { historyFailed = false }
        // 1.0: Android phone retired; its forwarded
        // notifications no longer surface anywhere.
        let items = (payload.items ?? []).filter {
            $0.source != "android" }
        let changed = items != history
        if changed {
            history = items
            saveHistoryCache()
        }
        if notificationsSheetOpen {
            markNotificationsRead()
        } else {
            syncBadge()
        }
        // No change, no widget wake-up (was: every fetch).
        if changed {
            WidgetCenter.shared.reloadTimelines(
                ofKind: "YangWidget")
            if let latest = history.first {
                LiveActivityManager.shared.noteLatest(
                    title: latest.title ?? "YANG",
                    body: latest.body ?? "")
            }
        }
    }

    private struct DevicesPayload: Decodable {
        var androidPaired: Bool?
        enum CodingKeys: String, CodingKey {
            case androidPaired = "android_paired"
        }
    }

    private func fetchDevices() {
        Task {
            guard let payload = await fetch(
                    "/api/devices/status",
                    as: DevicesPayload.self) else { return }
            applyDevices(payload)
        }
    }

    private func applyDevices(_ payload: DevicesPayload) {
        if androidPaired != payload.androidPaired {
            androidPaired = payload.androidPaired
        }
    }


    func toggleNotifications() {
        // Neither channel needs a local notification
        // permission of its own (Bark has its own APNs, YANG
        // is the in-app list); the switch is purely the
        // server-side on/off for sending.
        performToggle()
    }

    private func performToggle() {
        guard !togglingNotifications else { return }
        togglingNotifications = true
        Task {
            defer { togglingNotifications = false }
            struct Payload: Decodable {
                var ok: Bool?
                var notifications: Bool?
        var notificationsMode: String?
            }
            guard let payload = await fetch(
                    "/api/notifications/toggle", method: "POST",
                    as: Payload.self), payload.ok == true else {
                showTransient("通知开关操作失败，检查网络后重试")
                YangAPI.diag("notify_switch_failed")
                return
            }
            lastToggleAt = Date()
            notificationsOn = payload.notifications != false
            showTransient(notificationsOn ? "通知已开启" : "通知已关闭")
            YangAPI.diag(notificationsOn ? "notify_on"
                                         : "notify_off")
        }
    }

    /// Picker tap: switch channel optimistically so the
    /// segmented control moves at once, confirm with the
    /// server, roll back visibly if it does not confirm.
    func setNotificationsMode(_ mode: String) {
        guard PushManager.modes.contains(mode),
              mode != notificationsMode,
              !switchingNotificationsMode else { return }
        let previous = notificationsMode
        notificationsMode = mode
        lastModeChangeAt = Date()
        YangAPI.haptic()
        postNotificationsMode(mode, rollbackTo: previous)
        if mode == "yang" { fetchHistory() }
    }

    private func postNotificationsMode(_ mode: String,
                                       rollbackTo previous: String?) {
        switchingNotificationsMode = true
        Task {
            defer { switchingNotificationsMode = false }
            struct Payload: Decodable {
                var ok: Bool?
                var notificationsMode: String?
                enum CodingKeys: String, CodingKey {
                    case ok
                    case notificationsMode = "notifications_mode"
                }
            }
            guard let payload = await fetch(
                    "/api/notifications/mode", method: "POST",
                    body: ["mode": mode], as: Payload.self),
                  payload.ok == true,
                  payload.notificationsMode == mode else {
                if let previous {
                    notificationsMode = previous
                    showTransient("通知方式切换失败，检查网络后重试")
                }
                YangAPI.diag("notify_mode_switch_failed", mode)
                return
            }
            lastModeChangeAt = Date()
            // Per-source rules pin their own channel server-
            // side and would override the new global choice,
            // so re-pin every saved rule to the chosen
            // channel (enabled state untouched).
            if !pushRules.isEmpty {
                let rules: [String: [String: Any]] =
                    pushRules.mapValues {
                        ["enabled": $0.enabled != false,
                         "channel": mode]
                    }
                let result = try? await YangAPI.json(
                    "/api/notifications/rules", method: "POST",
                    body: ["rules": rules], authorized: true)
                if result?["ok"] as? Bool == true {
                    pushRules = pushRules.mapValues {
                        PushRule(enabled: $0.enabled, channel: mode)
                    }
                } else {
                    if previous != nil {
                        showTransient("推送来源同步失败")
                    }
                    YangAPI.diag("notify_rules_sync_failed", mode)
                }
            }
            if previous != nil {
                showTransient(mode == "bark"
                    ? "通知方式：Bark 锁屏推送"
                    : "通知方式：YANG 软件内接收")
            }
            YangAPI.diag("notify_mode_switched", mode)
        }
    }

    func setPushRule(source: String, enabled: Bool) {
        // A rule follows the currently chosen channel;
        // pinning bark here would silently override a
        // YANG selection the next time dispatch resolves.
        let channel = notificationsMode
        pushRules[source] = PushRule(enabled: enabled,
                                     channel: channel)
        Task {
            let result = try? await YangAPI.json(
                "/api/notifications/rules", method: "POST",
                body: ["source": source, "enabled": enabled,
                       "channel": channel], authorized: true)
            if result?["ok"] as? Bool != true {
                showTransient("推送规则保存失败")
                fetchSettings()
            }
        }
    }

    // MARK: - 首页设置 (后台二级菜单 only)

    /// Optimistic local edit + server patch; on failure
    /// say so and re-adopt the server truth after the
    /// guard window instead of silently diverging.
    private func postHomeSettings(_ patch: [String: Any]) {
        lastHomeLayoutChangeAt = Date()
        Task {
            let result = try? await YangAPI.json(
                "/api/settings", method: "POST",
                body: patch, authorized: true)
            if result?.isEmpty != false {
                showTransient("首页设置保存失败，检查网络后重试")
                YangAPI.diag("home_layout_save_failed")
                try? await Task.sleep(
                    nanoseconds: 11_000_000_000)
                fetchSettings()
            }
        }
    }

    func setCardEnabled(_ key: String, _ on: Bool) {
        cards[key] = on
        // greeting merged time+weather; keep the legacy
        // keys in step so old readers agree.
        if key == "greeting" {
            cards["time"] = on
            cards["weather"] = on
        }
        postHomeSettings(["cards": cards])
    }

    func moveCard(_ key: String, by offset: Int) {
        guard let index = cardsOrder.firstIndex(of: key)
        else { return }
        let target = index + offset
        guard cardsOrder.indices.contains(target) else { return }
        cardsOrder.swapAt(index, target)
        YangAPI.haptic()
        postHomeSettings(["cards_order": cardsOrder])
    }

    func setNavColumns(_ columns: Int) {
        navColumns = min(4, max(2, columns))
        postHomeSettings(["nav_columns": navColumns])
    }

    func setToolHidden(_ path: String, _ hidden: Bool) {
        if hidden {
            if !hiddenTools.contains(path) {
                hiddenTools.append(path)
            }
        } else {
            hiddenTools.removeAll { $0 == path }
        }
        postHomeSettings(["hidden_tools": hiddenTools])
    }

    /// `ordered` is the full nav list (built-in + custom,
    /// hidden included) as shown in 首页设置.
    func moveTool(_ path: String, in ordered: [String],
                  by offset: Int) {
        var list = ordered
        guard let index = list.firstIndex(of: path)
        else { return }
        let target = index + offset
        guard list.indices.contains(target) else { return }
        list.swapAt(index, target)
        toolsOrder = list
        YangAPI.haptic()
        postHomeSettings(["tools_order": list])
    }

    private func customToolsPatch() -> [[String: Any]] {
        customTools.map {
            ["name": $0.name,
             "description": $0.description ?? "",
             "path": $0.path]
        }
    }

    /// Add or replace (same path) a custom nav page.
    /// `replacing` carries the old path when editing, so
    /// order/hidden entries follow a changed address.
    func saveCustomTool(_ tool: CustomTool,
                        replacing oldPath: String? = nil) {
        if let oldPath, oldPath != tool.path {
            toolsOrder = toolsOrder.map {
                $0 == oldPath ? tool.path : $0 }
            hiddenTools = hiddenTools.map {
                $0 == oldPath ? tool.path : $0 }
            customTools.removeAll { $0.path == oldPath }
        }
        if let index = customTools.firstIndex(
            where: { $0.path == tool.path }) {
            customTools[index] = tool
        } else {
            customTools.append(tool)
            if !toolsOrder.contains(tool.path) {
                toolsOrder.append(tool.path)
            }
        }
        postHomeSettings([
            "custom_tools": customToolsPatch(),
            "tools_order": toolsOrder,
            "hidden_tools": hiddenTools,
        ])
    }

    func deleteCustomTool(_ path: String) {
        customTools.removeAll { $0.path == path }
        toolsOrder.removeAll { $0 == path }
        hiddenTools.removeAll { $0 == path }
        postHomeSettings([
            "custom_tools": customToolsPatch(),
            "tools_order": toolsOrder,
            "hidden_tools": hiddenTools,
        ])
    }

    private func saveHistoryCache() {
        let rows: [[String: Any]] = history.prefix(60).map {
            ["title": $0.title ?? "", "body": $0.body ?? "",
             "icon": $0.icon ?? "", "avatar": $0.avatar ?? "",
             "at": $0.at ?? 0, "source": $0.source ?? "",
             "url": $0.url ?? ""]
        }
        Task.detached(priority: .utility) {
            if let data = try? JSONSerialization.data(
                withJSONObject: rows) {
                UserDefaults.standard.set(
                    data, forKey: "yang-notify-cache")
            }
        }
    }

    private func loadHistoryCache() {
        guard let data = UserDefaults.standard.data(
                forKey: "yang-notify-cache"),
              let rows = try? JSONSerialization.jsonObject(
                with: data) as? [[String: Any]] else { return }
        history = rows.filter {
            ($0["source"] as? String) != "android"
        }.map { row in
            var item = NotifyItem()
            item.title = row["title"] as? String
            item.body = row["body"] as? String
            item.icon = row["icon"] as? String
            item.avatar = row["avatar"] as? String
            item.at = (row["at"] as? NSNumber)?.doubleValue
            item.source = row["source"] as? String
            item.url = row["url"] as? String
            return item
        }
    }

    func clearHistory() {
        Task {
            // Only clear locally once the server confirms;
            // clearing on failure made records vanish and
            // then resurrect on the next fetch.
            let ok: Bool
            ok = (try? await YangAPI.json(
                "/api/push/clear", method: "POST",
                authorized: true)) != nil
            if ok {
                history = []
                historyFailed = false
                lastReadAt = Date().timeIntervalSince1970
                UserDefaults.standard.removeObject(
                    forKey: "yang-notify-cache")
                syncBadge()
                showTransient("通知记录已清空")
            } else {
                showTransient("清空失败，检查网络后重试")
                YangAPI.diag("notify_history_clear_failed")
            }
        }
    }

    // MARK: - Location, weather, sunset

    private struct LocationCache: Codable {
        var lat: Double
        var lng: Double
        var at: Double
        var place: String
        var temp: Double?
        var code: Int?
    }

    private let cacheKey = "yang-native-location-cache"

    private var locationCache: LocationCache? {
        get {
            guard let data = UserDefaults.standard.data(forKey: cacheKey)
            else { return nil }
            return try? JSONDecoder().decode(LocationCache.self, from: data)
        }
        set {
            if let newValue,
               let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: cacheKey)
                // Mirror for the weather/sunset widgets (no-op if
                // free signing stripped the app group).
                UserDefaults(suiteName: "group.com.yang.workbench")?
                    .set(data, forKey: cacheKey)
                reportLocation(newValue)
            }
        }
    }

    /// Server copy of the location cache for the widgets. Free
    /// signing strips the app group, so the mirror above may never
    /// reach the widget extension and the weather widget showed
    /// 无权限 while the app was authorized. Reporting here (owner
    /// token) and reading back with the widget's read-only key
    /// makes the app's permission cover the widgets. Deduped by
    /// content and throttled, so the 30-minute cache refresh does
    /// not spam the server or the widget reload budget.
    private var lastReportedLocation = ""
    private var lastLocationReportAt = Date.distantPast

    private func reportLocation(_ cache: LocationCache) {
        let signature = "\(cache.lat),\(cache.lng),\(cache.place),"
            + "\(cache.temp ?? 0),\(cache.code ?? -1)"
        guard signature != lastReportedLocation
                || Date().timeIntervalSince(lastLocationReportAt) > 6 * 3600
        else { return }
        lastReportedLocation = signature
        lastLocationReportAt = Date()
        var body: [String: Any] = ["lat": cache.lat, "lng": cache.lng,
                                   "place": cache.place]
        if let temp = cache.temp { body["temp"] = temp }
        if let code = cache.code { body["code"] = code }
        Task {
            let ok = (try? await YangAPI.json(
                "/api/location/report", method: "POST",
                body: body, authorized: true))?["ok"] as? Bool == true
            guard ok else {
                // Retry on the next cache write / app activation.
                lastReportedLocation = ""
                return
            }
            WidgetCenter.shared.reloadTimelines(
                ofKind: "YangGreetingWidget")
            WidgetCenter.shared.reloadTimelines(
                ofKind: "YangServerWidget")
        }
    }

    /// Show the cached fix immediately; re-request only when it is
    /// over 30 minutes old, and keep the displayed weather/place
    /// unless the phone actually moved (>500 m).
    func startLocation() {
        if let override = weatherOverrideCoordinate() {
            // A picked region wins over GPS until cleared.
            if coordinate == nil
                || abs((coordinate?.latitude ?? 0)
                       - override.latitude) > 0.001 {
                loadWeather(at: override, announce: false)
            }
            return
        }
        if let cache = locationCache {
            apply(cache)
            // Even a fresh cache goes to the server once per
            // launch (deduped in reportLocation), so the widgets
            // have coordinates after an upgrade, not only after
            // the next 30-minute refresh.
            reportLocation(cache)
            guard Date().timeIntervalSince1970 - cache.at > 30 * 60
            else { return }
            requestLocation { [weak self] coordinate in
                guard let self, let coordinate else { return }
                let old = CLLocation(latitude: cache.lat,
                                     longitude: cache.lng)
                let new = CLLocation(latitude: coordinate.latitude,
                                     longitude: coordinate.longitude)
                if new.distance(from: old) <= 500 {
                    var refreshed = cache
                    refreshed.at = Date().timeIntervalSince1970
                    self.locationCache = refreshed
                } else {
                    self.loadWeather(at: coordinate, announce: false)
                }
            }
            return
        }
        // Denied and no cache: weather/sunset cards simply
        // never appear. Say why once per launch instead of
        // leaving two cards silently missing.
        let status = CLLocationManager().authorizationStatus
        if status == .denied || status == .restricted {
            if !locationDeniedHintShown {
                locationDeniedHintShown = true
                showTransient("定位已关闭，天气和日落不可用")
            }
            return
        }
        // First-ever grant: immediate feedback and jump to
        // the weather card once it exists (pending-card
        // mechanism in HomeView), instead of leaving the
        // user staring at the greeting card wondering.
        let firstGrant = CLLocationManager().authorizationStatus
            == .notDetermined
        requestLocation { [weak self] coordinate in
            guard let self else { return }
            if let coordinate {
                self.loadWeather(at: coordinate,
                                 announce: firstGrant)
            } else if firstGrant {
                self.showTransient("定位未开启")
            }
        }
    }

    private func requestLocation(
        _ completion: @escaping (CLLocationCoordinate2D?) -> Void) {
        LocationManager.shared.onResult = { result in
            DispatchQueue.main.async {
                if let lat = result["lat"] as? Double,
                   let lng = result["lng"] as? Double {
                    completion(CLLocationCoordinate2D(latitude: lat,
                                                      longitude: lng))
                } else {
                    completion(nil)
                }
            }
        }
        LocationManager.shared.request()
    }

    private func apply(_ cache: LocationCache) {
        coordinate = CLLocationCoordinate2D(latitude: cache.lat,
                                            longitude: cache.lng)
        place = cache.place
        if let temp = cache.temp, let code = cache.code {
            weather = Weather(temp: temp, code: code)
        }
    }

    private func weatherOverrideCoordinate()
        -> CLLocationCoordinate2D? {
        let lat = UserDefaults.standard.double(
            forKey: "yang-weather-place-lat")
        let lng = UserDefaults.standard.double(
            forKey: "yang-weather-place-lng")
        guard weatherPlaceOverride != nil,
              lat != 0 || lng != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: lat,
                                      longitude: lng)
    }

    /// Pick a weather region by search result; persisted
    /// and used by the card, sheet and widgets (reported
    /// to the server like a GPS fix).
    func setWeatherPlace(name: String, lat: Double,
                         lng: Double) {
        weatherPlaceOverride = name
        place = name
        UserDefaults.standard.set(
            name, forKey: "yang-weather-place-name")
        UserDefaults.standard.set(
            lat, forKey: "yang-weather-place-lat")
        UserDefaults.standard.set(
            lng, forKey: "yang-weather-place-lng")
        loadWeather(at: CLLocationCoordinate2D(
            latitude: lat, longitude: lng), announce: false)
        showTransient("天气地区：" + name)
    }

    func clearWeatherPlace() {
        weatherPlaceOverride = nil
        for key in ["yang-weather-place-name",
                    "yang-weather-place-lat",
                    "yang-weather-place-lng"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        showTransient("天气地区：跟随定位")
        startLocation()
    }

    struct PlaceResult: Identifiable {
        var id: String { name + "\(lat),\(lng)" }
        var name: String
        var detail: String
        var lat: Double
        var lng: Double
    }

    /// Region search (Open-Meteo geocoding, Chinese names).
    func searchPlaces(_ query: String) async -> [PlaceResult] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty,
              let encoded = text.addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string:
                "https://geocoding-api.open-meteo.com/v1/search?name="
                + encoded + "&count=6&language=zh&format=json")
        else { return [] }
        struct Payload: Decodable {
            struct Row: Decodable {
                var name: String
                var latitude: Double
                var longitude: Double
                var admin1: String?
                var country: String?
            }
            var results: [Row]?
        }
        guard let payload = await fetch(
            URLRequest(url: url), as: Payload.self)
        else { return [] }
        return (payload.results ?? []).map { row in
            PlaceResult(
                name: row.name,
                detail: [row.admin1, row.country]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty && $0 != row.name }
                    .joined(separator: " · "),
                lat: row.latitude, lng: row.longitude)
        }
    }

    private func loadWeather(at coordinate: CLLocationCoordinate2D,
                             announce: Bool) {
        self.coordinate = coordinate
        Task {
            struct WeatherPayload: Decodable {
                struct Current: Decodable {
                    var temperature: Double
                    var code: Int
                    var feelsLike: Double?
                    var humidity: Int?
                    var precipitation: Double?
                    var isDay: Int?
                    var windSpeed: Double?
                    var windDirection: Int?
                    var pressure: Double?
                    enum CodingKeys: String, CodingKey {
                        case temperature = "temperature_2m"
                        case code = "weather_code"
                        case feelsLike = "apparent_temperature"
                        case humidity = "relative_humidity_2m"
                        case precipitation
                        case isDay = "is_day"
                        case windSpeed = "wind_speed_10m"
                        case windDirection = "wind_direction_10m"
                        case pressure = "surface_pressure"
                    }
                }
                struct Hourly: Decodable {
                    var time: [Double]
                    var temperature: [Double?]
                    var code: [Int?]
                    var rainProb: [Int?]?
                    enum CodingKeys: String, CodingKey {
                        case time
                        case temperature = "temperature_2m"
                        case code = "weather_code"
                        case rainProb =
                            "precipitation_probability"
                    }
                }
                struct Daily: Decodable {
                    var time: [Double]
                    var code: [Int?]
                    var hi: [Double?]
                    var lo: [Double?]
                    var rainProb: [Int?]?
                    var sunrise: [Double?]?
                    var sunset: [Double?]?
                    enum CodingKeys: String, CodingKey {
                        case time
                        case code = "weather_code"
                        case hi = "temperature_2m_max"
                        case lo = "temperature_2m_min"
                        case rainProb =
                            "precipitation_probability_max"
                        case sunrise, sunset
                    }
                }
                var current: Current?
                var hourly: Hourly?
                var daily: Daily?
            }
            struct PlacePayload: Decodable {
                var city: String?
                var locality: String?
                var principalSubdivision: String?
            }
            let weatherURL = URL(string:
                "https://api.open-meteo.com/v1/forecast?latitude=\(coordinate.latitude)&longitude=\(coordinate.longitude)"
                + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m,wind_direction_10m,surface_pressure"
                + "&hourly=temperature_2m,precipitation_probability,weather_code"
                + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"
                + "&timeformat=unixtime&forecast_days=7&timezone=auto")!
            let placeURL = URL(string:
                "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=\(coordinate.latitude)&longitude=\(coordinate.longitude)&localityLanguage=zh")!
            async let weatherPayload = fetch(URLRequest(url: weatherURL),
                                             as: WeatherPayload.self)
            async let placePayload = fetch(URLRequest(url: placeURL),
                                           as: PlacePayload.self)
            let (weatherResult, placeResult) =
                await (weatherPayload, placePayload)
            if let current = weatherResult?.current {
                var detail = Weather(temp: current.temperature,
                                     code: current.code)
                detail.feelsLike = current.feelsLike
                detail.humidity = current.humidity
                detail.precipitation = current.precipitation
                detail.windSpeed = current.windSpeed
                detail.windDirection = current.windDirection
                detail.pressure = current.pressure
                detail.isDay = current.isDay.map { $0 == 1 }
                let now = Date().timeIntervalSince1970
                if let hourly = weatherResult?.hourly {
                    detail.hourly = hourly.time.indices
                        .compactMap { i in
                            guard hourly.time[i] >= now - 3600,
                                  i < hourly.temperature.count,
                                  let temp =
                                    hourly.temperature[i]
                            else { return nil }
                            return HourPoint(
                                at: hourly.time[i], temp: temp,
                                code: (i < hourly.code.count
                                    ? hourly.code[i] : nil) ?? 3,
                                rainProb: hourly.rainProb
                                    .flatMap {
                                        i < $0.count ? $0[i] : nil
                                    })
                        }
                        .prefix(24).map { $0 }
                }
                if let daily = weatherResult?.daily {
                    detail.daily = daily.time.indices
                        .compactMap { i in
                            guard i < daily.hi.count,
                                  i < daily.lo.count,
                                  let hi = daily.hi[i],
                                  let lo = daily.lo[i]
                            else { return nil }
                            return DayPoint(
                                at: daily.time[i], hi: hi, lo: lo,
                                code: (i < daily.code.count
                                    ? daily.code[i] : nil) ?? 3,
                                rainProb: daily.rainProb
                                    .flatMap {
                                        i < $0.count ? $0[i] : nil
                                    })
                        }
                    if let rise = daily.sunrise?.first ?? nil {
                        detail.sunrise = Date(
                            timeIntervalSince1970: rise)
                    }
                    if let set = daily.sunset?.first ?? nil {
                        detail.sunset = Date(
                            timeIntervalSince1970: set)
                    }
                }
                weather = detail
            }
            let name = weatherPlaceOverride
                ?? placeResult?.city ?? placeResult?.locality
                ?? placeResult?.principalSubdivision ?? ""
            if !name.isEmpty { place = name }
            // Both lookups failed: do not stamp the old
            // city/weather onto the new coordinate for the
            // next 30 minutes (widgets included). The next
            // activation retries instead.
            guard weatherResult?.current != nil
                    || placeResult != nil else {
                if announce {
                    showTransient("定位开启成功")
                    NotificationCenter.default.post(
                        name: .yangHomeCard, object: "weather")
                }
                return
            }
            locationCache = LocationCache(
                lat: coordinate.latitude, lng: coordinate.longitude,
                at: Date().timeIntervalSince1970, place: place,
                temp: weather?.temp, code: weather?.code)
            if announce {
                showTransient(place.isEmpty
                              ? "定位开启成功"
                              : "定位开启成功 · \(place)")
                NotificationCenter.default.post(
                    name: .yangHomeCard, object: "weather")
            }
        }
    }

    /// Sunrise/sunset for today at the current coordinate
    /// (SunCalc, same math as the web homepage).
    var sunTimes: (sunrise: Date, sunset: Date)? {
        guard let coordinate else { return nil }
        let rad = Double.pi / 180
        let dayMs = 86400000.0
        let j1970 = 2440588.0
        let j2000 = 2451545.0
        let date = Date()
        let days = date.timeIntervalSince1970 * 1000 / dayMs
            - 0.5 + j1970 - j2000
        let lw = rad * -coordinate.longitude
        let phi = rad * coordinate.latitude
        let n = (days - 0.0009 - lw / (2 * .pi)).rounded()
        let ds = 0.0009 + lw / (2 * .pi) + n
        let m = rad * (357.5291 + 0.98560028 * ds)
        let l = m + rad * (1.9148 * sin(m) + 0.02 * sin(2 * m)
                           + 0.0003 * sin(3 * m)) + rad * 102.9372 + .pi
        let e = rad * 23.4397
        let dec = asin(sin(e) * sin(l))
        // Clamp: polar day/night pushes the argument past
        // [-1, 1] and acos(NaN) dates crash Int() downstream.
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

