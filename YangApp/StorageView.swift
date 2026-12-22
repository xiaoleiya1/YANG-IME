import AVKit
import CryptoKit
import SwiftUI
import UIKit

/// 备份存储：备份目标（服务器网盘 / Windows 电脑 / 双份）、
/// 电脑在线与容量状态、电脑里已备份照片的预览。
///
/// Server contract (owner token on every call, via YangAPI):
/// - GET/POST /api/storage/settings
///     {target: "server"|"pc"|"both"}
///     No keep-copy option: target=pc deletes the server
///     relay copy once the PC ack hash verifies; only the
///     explicit server/both targets keep a server copy.
///     There is no separate keep-copy switch: the target
///     rows themselves state what happens to the server
///     copy (pc deletes the relay after ack, both keeps it).
/// - GET /api/storage/status
///     {online, name, total_bytes, used_bytes, queue_count,
///      lan_url, lan_token, ...}
/// - GET /api/storage/index?offset=&limit=
///     {total, items: [{id, name, rel, size, mtime, kind}]}
/// - GET /api/storage/thumb?id=
/// - Originals: LAN-direct first (status lan_url + lan_token,
///   header X-Yang-Key, GET /file?rel=), falling back to
///   POST /api/storage/pull then polling
///   GET /api/storage/file?id= until the PC has pushed the
///   file up to the server.
///
/// Field parsing is deliberately tolerant (aliases, nested
/// pc/settings objects, numbers as strings): the server side
/// is evolving in parallel and a renamed field must degrade
/// to a missing row, never a dead page.
///
/// Presented two ways: pushed from Settings (onBack == nil,
/// navigation bar owns the title) or full-screen from
/// 相册 / 网盘 (onBack shows the native page header).
/// Internal page in every flavor (云空间 single / full
/// settings): its back is a hierarchy return, kept as-is;
/// no settings gear here — this page already is the
/// backup-settings page, a gear would loop.
struct StorageView: View {
    var onBack: (() -> Void)? = nil

    @StateObject private var toast = ToastCenter()
    @State private var unlocked: Bool?
    @State private var target = "server"
    @State private var settingsLoaded = false
    @State private var settingsError = ""
    @State private var saving = false
    @State private var status: StorageStatus?
    @State private var statusError = ""
    @State private var items: [StorageItem] = []
    @State private var total = 0
    @State private var hasMore = false
    @State private var loadingIndex = false
    @State private var indexLoaded = false
    @State private var indexError = ""
    @State private var viewerItem: StorageItem?
    @State private var loadGeneration = 0
    @State private var verifying = false
    @State private var verifyText = ""

    private let pageSize = 120

    var body: some View {
        VStack(spacing: 0) {
            if let onBack {
                NativePageHeader(title: "备份存储", onBack: onBack)
            }
            Group {
                if unlocked == nil {
                    Spacer()
                    ProgressView().tint(YangTheme.secondary)
                    Spacer()
                } else if unlocked == false {
                    AuthGateView(title: "备份存储") {
                        unlocked = true
                        Task { await loadAll() }
                    }
                } else {
                    content
                }
            }
        }
        .background(YangBackground())
        .foregroundStyle(YangTheme.text)
        .tint(YangTheme.accent)
        .toastOverlay(toast)
        .navigationTitle(onBack == nil ? "备份存储" : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            guard unlocked == nil else { return }
            let ok = await YangAPI.ensureSession()
            unlocked = ok
            guard ok else { return }
            await loadAll()
            // 电脑在线/队列是活状态：停留期间每 20 秒静默刷新，
            // 离开页面 .task 自动取消。看大图时也继续刷新，
            // 局域网地址保持新鲜。
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled else { break }
                await loadStatus(silent: true)
            }
        }
        .fullScreenCover(item: $viewerItem) { item in
            StorageViewer(item: item, status: status, toast: toast)
        }
    }

    private var content: some View {
        GeometryReader { geo in
            ScrollView {
                LazyVStack(alignment: .leading,
                       spacing: YangLayout.sectionGap) {
                    // 横屏/宽屏：目标与电脑状态并排，
                    // 竖屏上下排，同一套玻璃卡片。
                    if geo.size.width >= 720 {
                        HStack(alignment: .top, spacing: 16) {
                            targetSection
                                .frame(maxWidth: .infinity)
                            statusSection
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        targetSection
                        statusSection
                    }
                    indexSection
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await loadAll() }
        }
    }

    // MARK: - 备份目标

    private struct TargetOption {
        var value: String
        var title: String
        var subtitle: String
        var symbol: String
    }

    private var targetOptions: [TargetOption] {
        [
            TargetOption(value: "server", title: "服务器网盘",
                         subtitle: serverSubtitle,
                         symbol: "externaldrive.fill"),
            TargetOption(value: "pc", title: "Windows 电脑",
                         subtitle: "容量大 · 电脑确认后服务器中转自动删除",
                         symbol: "desktopcomputer"),
            TargetOption(value: "both", title: "双份",
                         subtitle: "服务器副本保留 · 电脑也留一份",
                         symbol: "square.on.square"),
        ]
    }

    private var serverSubtitle: String {
        if let total = status?.serverTotal, total > 0 {
            var text = "共 \(Self.sizeText(total))"
            if let used = status?.serverUsed {
                text += " · 已用 \(Self.sizeText(used))"
            }
            return text
        }
        return "40 GB · 随时可看"
    }

    private var targetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            YangSectionTitle("备份目标")
            VStack(spacing: 0) {
                ForEach(Array(targetOptions.enumerated()),
                        id: \.element.value) { index, option in
                    if index > 0 { YangRowDivider(inset: 52) }
                    Button {
                        YangAPI.haptic()
                        save(target: option.value)
                    } label: {
                        HStack(spacing: 12) {
                            StorageRowIcon(symbol: option.symbol)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.title)
                                    .foregroundStyle(YangTheme.text)
                                Text(option.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(
                                        YangTheme.secondary)
                            }
                            Spacer()
                            if saving && target == option.value {
                                ProgressView()
                            } else {
                                Image(systemName: target == option.value
                                      ? "checkmark.circle.fill"
                                      : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(
                                        target == option.value
                                            ? YangTheme.accent
                                            : YangTheme.secondary
                                                .opacity(0.45))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 11)
                        .background(
                            target == option.value
                                ? YangTheme.accent.opacity(0.10)
                                : Color.clear,
                            in: RoundedRectangle(
                                cornerRadius: 16,
                                style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!settingsLoaded || saving)
                    .accessibilityLabel(
                        "\(option.title)\(target == option.value ? "，当前选择" : "")")
                }
                if !settingsError.isEmpty {
                    HStack(spacing: 10) {
                        Text(settingsError)
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                        Spacer()
                        Button("重试") {
                            Task { await loadSettings() }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(YangTheme.accent)
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 8)
                }
            }
            .yangGroupedCard()
            .opacity(settingsLoaded ? 1 : 0.55)
        }
    }

    // MARK: - 电脑状态

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            YangSectionTitle("电脑状态")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(status?.online == true
                              ? YangTheme.accent : YangTheme.secondary.opacity(0.5))
                        .frame(width: 10, height: 10)
                    Text(status?.name ?? "Windows 电脑")
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                    Text(onlineText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(status?.online == true
                                         ? YangTheme.accent
                                         : YangTheme.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .glassCapsule(interactive: false,
                                      tint: status?.online == true
                                          ? YangTheme.accent.opacity(0.14)
                                          : nil)
                    Spacer()
                    Button {
                        YangAPI.haptic()
                        Task { await loadStatus(silent: false) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(YangTheme.text)
                            .frame(width: 32, height: 32)
                            .glassCapsule()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("刷新电脑状态")
                }
                if let status, let total = status.totalBytes,
                   total > 0 {
                    let used = status.usedBytes ?? 0
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: min(used, total),
                                     total: total)
                            .tint(YangTheme.accent)
                        HStack {
                            Text("已用 \(Self.sizeText(used)) / "
                                 + "\(Self.sizeText(total))")
                            Spacer()
                            if let free = status.freeBytes {
                                Text("可用 \(Self.sizeText(free))")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                    }
                }
                HStack(spacing: 18) {
                    Label("待同步 \(status?.queueCount.map { String($0) } ?? "—") 个",
                          systemImage: "tray.and.arrow.up")
                    if let count = status?.itemCount {
                        Label("已备份 \(count) 项",
                              systemImage: "photo.on.rectangle")
                    }
                    if status?.lanURL != nil,
                       status?.online == true {
                        Label("可局域网直连", systemImage: "wifi")
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(YangTheme.secondary)
                if let lastSeen = status?.lastSeen,
                   status?.online != true {
                    Text("上次在线 \(Self.dateText(lastSeen))")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                if !statusError.isEmpty {
                    Text(statusError)
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                }
                HStack(spacing: 10) {
                    Button {
                        Task { await verifyBackup() }
                    } label: {
                        Label(verifying ? "校验中…" : "校验备份",
                              systemImage: "checkmark.shield")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(YangTheme.accent)
                    .disabled(verifying)
                    if !verifyText.isEmpty {
                        Text(verifyText)
                            .font(.caption)
                            .foregroundStyle(
                                YangTheme.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: YangLayout.radiusCard)
        }
    }

    private var onlineText: String {
        switch status?.online {
        case .some(true): return "在线"
        case .some(false): return "离线"
        case .none: return status == nil ? "读取中…" : "状态未知"
        }
    }

    // MARK: - 电脑相册预览

    private var indexSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                YangSectionTitle("电脑相册")
                Spacer()
                if indexLoaded {
                    Text(hasMore ? "已加载 \(items.count) 项"
                         : "共 \(total) 项")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            if !indexError.isEmpty, items.isEmpty {
                VStack(spacing: 10) {
                    Text(indexError)
                        .foregroundStyle(YangTheme.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") { Task { await loadIndex(reset: true) } }
                        .yangGlassButton()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else if indexLoaded, items.isEmpty, !loadingIndex {
                VStack(spacing: 8) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(YangTheme.accent)
                    Text(status?.online == false
                         ? "电脑离线，暂时读不到备份"
                         : "电脑里还没有备份")
                        .foregroundStyle(YangTheme.secondary)
                    Text("备份目标选电脑或双份后，照片会出现在这里")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .glassCard(radius: YangLayout.radiusCard)
            } else {
                ForEach(Array(sections.enumerated()),
                        id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 8) {
                        if !section.title.isEmpty {
                            Text(section.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(YangTheme.secondary)
                                .padding(.leading, 4)
                        }
                        LazyVGrid(
                            columns: [GridItem(
                                .adaptive(minimum: 92,
                                          maximum: 140),
                                spacing: 6)],
                            spacing: 6) {
                            ForEach(section.items) { item in
                                StorageCell(item: item)
                                    .onTapGesture {
                                        YangAPI.haptic()
                                        viewerItem = item
                                    }
                                    .onAppear {
                                        if item == items.last {
                                            Task {
                                                await loadIndex(
                                                    reset: false)
                                            }
                                        }
                                    }
                            }
                        }
                    }
                }
                if loadingIndex {
                    HStack {
                        Spacer()
                        ProgressView().tint(YangTheme.secondary)
                        Spacer()
                    }
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private struct Section {
        var title: String
        var items: [StorageItem]
    }

    private var sections: [Section] {
        // Date-group like 相册 when the index carries times;
        // one untitled grid when it does not.
        guard items.contains(where: { $0.date != nil }) else {
            return items.isEmpty ? [] : [Section(title: "",
                                                 items: items)]
        }
        var result: [Section] = []
        for item in items {
            let title = item.date.map(AlbumView.dayTitle) ?? "更早"
            if result.last?.title == title {
                result[result.count - 1].items.append(item)
            } else {
                result.append(Section(title: title, items: [item]))
            }
        }
        return result
    }

    /// Backup verification: re-read status + index and
    /// cross-check counts and queue, plain verdict.
    @MainActor
    private func verifyBackup() async {
        verifying = true
        verifyText = ""
        await loadStatus(silent: true)
        await loadIndex(reset: true)
        var parts: [String] = []
        if let count = status?.itemCount {
            parts.append("已备份 \(count) 项")
        }
        parts.append("索引共 \(total) 项")
        if let queue = status?.queueCount {
            parts.append(queue == 0
                ? "队列已清空" : "待同步 \(queue) 个")
        }
        parts.append(status?.online == true
            ? "电脑在线" : "电脑离线")
        verifyText = parts.joined(separator: " · ")
        verifying = false
        YangAPI.diag("storage_verify_done", verifyText)
    }

    // MARK: - Loading

    @MainActor
    private func loadAll() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await loadSettings() }
            group.addTask { await loadStatus(silent: false) }
            group.addTask { await loadIndex(reset: true) }
        }
    }

    @MainActor
    private func loadSettings() async {
        do {
            let object = try await YangAPI.json(
                "/api/storage/settings", authorized: true)
            if applySettings(object) {
                settingsLoaded = true
                settingsError = ""
            } else if !settingsLoaded {
                // Empty/unknown payload: keep defaults visible
                // but do not let a tap overwrite the server
                // with a guess.
                settingsError = "读不到备份目标，下拉重试"
            }
        } catch {
            YangAPI.diag("storage_settings_failed",
                         YangAPI.friendly(error))
            if !settingsLoaded {
                settingsError = "读取失败："
                    + YangAPI.friendly(error)
            }
        }
    }

    /// Returns false when the payload carried no target
    /// (e.g. an empty echo).
    @discardableResult
    private func applySettings(_ object: [String: Any]) -> Bool {
        let dict = StorageParse.merged(object)
        var found = false
        if let raw = StorageParse.string(
            dict, ["target", "backup_target", "destination",
                   "storage_target", "mode"]) {
            target = Self.normalizedTarget(raw)
            found = true
        }
        return found
    }

    static func normalizedTarget(_ raw: String) -> String {
        let value = raw.lowercased()
        if value.contains("both") || value.contains("dual")
            || value.contains("double") || value.contains("双")
            || (value.contains("server")
                && (value.contains("pc")
                    || value.contains("windows")
                    || value.contains("computer"))) {
            return "both"
        }
        if value.contains("pc") || value.contains("windows")
            || value.contains("computer")
            || value.contains("desktop") || value.contains("电脑") {
            return "pc"
        }
        return "server"
    }

    private func save(target newTarget: String) {
        guard settingsLoaded, !saving else { return }
        guard newTarget != target else { return }
        let oldTarget = target
        // Optimistic: the check moves now, rolls back with a
        // plain reason if the server refuses.
        target = newTarget
        saving = true
        Task { @MainActor in
            do {
                let object = try await YangAPI.json(
                    "/api/storage/settings", method: "POST",
                    body: ["target": newTarget],
                    authorized: true)
                applySettings(object)
                settingsError = ""
                toast.show("备份目标已保存")
                YangAPI.diag("storage_settings_saved", newTarget)
                await loadStatus(silent: true)
            } catch {
                target = oldTarget
                toast.show("备份目标保存失败："
                           + YangAPI.friendly(error))
                YangAPI.diag("storage_settings_save_failed",
                             YangAPI.friendly(error))
            }
            saving = false
        }
    }

    @MainActor
    private func loadStatus(silent: Bool) async {
        do {
            let object = try await YangAPI.json(
                "/api/storage/status", authorized: true)
            status = StorageStatus.parse(object)
            statusError = ""
        } catch {
            YangAPI.diag("storage_status_failed",
                         YangAPI.friendly(error))
            if !silent, status == nil {
                statusError = "电脑状态读取失败："
                    + YangAPI.friendly(error)
            }
        }
    }

    @MainActor
    private func loadIndex(reset: Bool) async {
        if reset {
            loadGeneration += 1
        } else {
            guard !loadingIndex, hasMore else { return }
        }
        let generation = loadGeneration
        loadingIndex = true
        defer {
            if generation == loadGeneration { loadingIndex = false }
        }
        let offset = reset ? 0 : items.count
        do {
            let data = try await YangAPI.data(YangAPI.request(
                "/api/storage/index?offset=\(offset)"
                    + "&limit=\(pageSize)", authorized: true))
            guard generation == loadGeneration else { return }
            let (page, pageTotal) = StorageItem.parseIndex(data)
            if reset {
                items = page
            } else {
                let known = Set(items.map(\.id))
                items += page.filter { !known.contains($0.id) }
            }
            total = pageTotal ?? items.count
            // More pages only when this page came back full
            // and actually added items: a server that ignores
            // offset returns the same page again, and paging
            // on that would loop forever. (No total in the
            // payload must not block paging either.)
            hasMore = page.count >= pageSize
                && (pageTotal == nil || items.count < total)
                && (reset || items.count > offset)
            indexLoaded = true
            indexError = ""
        } catch {
            guard generation == loadGeneration else { return }
            YangAPI.diag("storage_index_failed",
                         YangAPI.friendly(error))
            indexLoaded = true
            if items.isEmpty {
                indexError = "电脑相册读取失败："
                    + YangAPI.friendly(error)
            } else if !reset {
                toast.show("加载更多失败："
                           + YangAPI.friendly(error) + "，下拉重试")
            }
        }
    }

    static func sizeText(_ bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = bytes
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        if unit == 0 { return "\(Int(value)) B" }
        return String(format: "%.1f %@", value, units[unit])
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

private struct StorageRowIcon: View {
    var symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(YangTheme.accent)
            .frame(width: 30, height: 30)
            .background(YangTheme.aurora.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 9,
                                             style: .continuous))
    }
}

// MARK: - Models & tolerant parsing

struct StorageStatus {
    var online: Bool?
    var name: String?
    var totalBytes: Double?
    var usedBytes: Double?
    var freeBytes: Double?
    var queueCount: Int?
    var itemCount: Int?
    var lanURL: String?
    var lanToken: String?
    var lastSeen: Date?
    var serverTotal: Double?
    var serverUsed: Double?

    static func parse(_ object: [String: Any]) -> StorageStatus {
        var dict = StorageParse.merged(object)
        // Server shape: {pc:{online,name,storage:{lan_url,...}},
        // pcs:[...], pc_storage:{...}, queue:{pending_pc}}.
        // Flatten the storage nest + queue, and when no PC is
        // bound yet (pc == null) fall back to the online PC with
        // the largest disk instead of showing 状态未知.
        var pcDict = object["pc"] as? [String: Any]
        if pcDict == nil, let pcs = object["pcs"] as? [[String: Any]] {
            pcDict = pcs.filter {
                ($0["online"] as? Bool) == true
            }.max {
                let a = (($0["storage"] as? [String: Any])?["total"]
                         as? NSNumber)?.doubleValue ?? 0
                let b = (($1["storage"] as? [String: Any])?["total"]
                         as? NSNumber)?.doubleValue ?? 0
                return a < b
            }
        }
        if let pcDict {
            for (k, v) in pcDict { dict[k] = v }
            if let storage = pcDict["storage"] as? [String: Any] {
                for (k, v) in storage { dict[k] = v }
            }
        }
        if let storage = object["pc_storage"] as? [String: Any],
           !storage.isEmpty {
            for (k, v) in storage { dict[k] = v }
        }
        if let queue = object["queue"] as? [String: Any] {
            dict["queue_count"] = queue["pending_pc"]
                ?? queue["pending"] ?? queue["total"]
        }
        var status = StorageStatus()
        status.online = StorageParse.bool(
            dict, ["pc_online", "computer_online", "windows_online",
                   "online", "is_online", "connected",
                   "pc_connected"])
        status.name = StorageParse.string(
            dict, ["pc_name", "computer_name", "device_name",
                   "hostname", "name"])
        status.totalBytes = StorageParse.double(
            dict, ["total_bytes", "capacity_bytes", "disk_total",
                   "total", "capacity", "disk_capacity",
                   "disk_total_bytes"])
        status.usedBytes = StorageParse.double(
            dict, ["used_bytes", "disk_used", "used",
                   "disk_used_bytes"])
        status.freeBytes = StorageParse.double(
            dict, ["free_bytes", "disk_free", "free",
                   "available_bytes", "available"])
        if status.freeBytes == nil,
           let total = status.totalBytes,
           let used = status.usedBytes {
            status.freeBytes = max(0, total - used)
        }
        status.queueCount = StorageParse.int(
            dict, ["queue_count", "queue", "pending_count",
                   "pending", "queued", "backlog"])
        status.itemCount = StorageParse.int(
            dict, ["item_count", "total_items", "file_count",
                   "photo_count", "count"])
        status.lanURL = StorageParse.string(
            dict, ["lan_url", "lanUrl", "lan_address"])
        status.lanToken = StorageParse.string(
            dict, ["lan_token", "lanToken", "lan_key"])
        if let seen = StorageParse.double(
            dict, ["last_seen", "lastSeen", "last_online",
                   "seen_at"]) {
            status.lastSeen = StorageParse.date(seen)
        }
        // Server quota rides along when the server sends it;
        // read it from its own nest so its used/total never
        // collide with the PC's.
        if let server = object["server"] as? [String: Any] {
            status.serverTotal = StorageParse.double(
                server, ["total_bytes", "total", "capacity",
                         "quota_bytes", "quota"])
            status.serverUsed = StorageParse.double(
                server, ["used_bytes", "used"])
        }
        status.serverTotal = status.serverTotal
            ?? StorageParse.double(
                dict, ["server_total_bytes", "server_total",
                       "server_quota_bytes", "server_quota"])
        status.serverUsed = status.serverUsed
            ?? StorageParse.double(
                dict, ["server_used_bytes", "server_used"])
        return status
    }
}

struct StorageItem: Identifiable, Equatable {
    var id: String
    var name: String
    var rel: String
    var size: Double?
    var mtime: Double?
    var takenAt: Double?
    var kind: String

    var ext: String {
        (name.split(separator: ".").last.map(String.init) ?? "")
            .lowercased()
    }
    var isVideo: Bool {
        kind.contains("video")
            || ["mp4", "mov", "m4v", "webm", "mkv", "avi"]
                .contains(ext)
    }
    var isImage: Bool {
        kind.contains("image") || kind == "photo"
            || ["jpg", "jpeg", "png", "gif", "webp", "heic",
                "heif", "bmp", "tiff", "tif"].contains(ext)
    }
    var date: Date? {
        let stamp = (takenAt ?? 0) > 0 ? takenAt : mtime
        guard let stamp, stamp > 0 else { return nil }
        return StorageParse.date(stamp)
    }

    static func parseIndex(_ data: Data) -> ([StorageItem], Int?) {
        guard let raw = try? JSONSerialization.jsonObject(with: data)
        else { return ([], nil) }
        if let array = raw as? [[String: Any]] {
            return (array.compactMap(parse), array.count)
        }
        guard let dict = raw as? [String: Any] else {
            return ([], nil)
        }
        let merged = StorageParse.merged(dict)
        var list: [[String: Any]] = []
        for key in ["items", "files", "photos", "list", "index"] {
            if let array = merged[key] as? [[String: Any]] {
                list = array
                break
            }
        }
        let total = StorageParse.int(
            merged, ["total", "count", "total_items", "item_count"])
        return (list.compactMap(parse), total)
    }

    static func parse(_ dict: [String: Any]) -> StorageItem? {
        let rel = StorageParse.string(
            dict, ["rel", "rel_path", "relative_path", "path",
                   "file_path"]) ?? ""
        var name = StorageParse.string(
            dict, ["name", "filename", "file_name"]) ?? ""
        if name.isEmpty, !rel.isEmpty {
            name = (rel as NSString).lastPathComponent
        }
        let id = StorageParse.string(
            dict, ["id", "file_id", "item_id"])
            ?? (rel.isEmpty ? name : rel)
        guard !id.isEmpty else { return nil }
        if name.isEmpty { name = id }
        return StorageItem(
            id: id, name: name,
            rel: rel.isEmpty ? name : rel,
            size: StorageParse.double(dict, ["size", "bytes",
                                             "file_size"]),
            mtime: StorageParse.double(dict, ["mtime", "modified",
                                              "modified_at"]),
            takenAt: StorageParse.double(
                dict, ["taken_at", "takenAt", "created_at",
                       "created"]),
            kind: (StorageParse.string(
                dict, ["kind", "type", "mime", "media_type"])
                ?? "").lowercased())
    }
}

enum StorageParse {
    /// Flatten one level of nesting (settings/status/pc/…)
    /// so field lookup does not care which nest the server
    /// chose. Top-level keys win over nested ones.
    static func merged(_ object: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for key in ["settings", "status", "pc", "computer",
                    "windows", "device", "data"] {
            if let nested = object[key] as? [String: Any] {
                for (name, value) in nested {
                    result[name] = value
                }
            }
        }
        for (name, value) in object {
            result[name] = value
        }
        return result
    }

    static func string(_ dict: [String: Any],
                       _ keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty {
                return value
            }
            if let value = dict[key] as? NSNumber {
                return value.stringValue
            }
        }
        return nil
    }

    static func bool(_ dict: [String: Any],
                     _ keys: [String]) -> Bool? {
        for key in keys {
            if let value = dict[key] as? Bool { return value }
            if let value = dict[key] as? NSNumber {
                return value.boolValue
            }
            if let value = dict[key] as? String {
                switch value.lowercased() {
                case "true", "1", "yes", "on": return true
                case "false", "0", "no", "off": return false
                default: break
                }
            }
        }
        return nil
    }

    static func double(_ dict: [String: Any],
                       _ keys: [String]) -> Double? {
        for key in keys {
            if let value = dict[key] as? NSNumber {
                return value.doubleValue
            }
            if let value = dict[key] as? String,
               let number = Double(value) {
                return number
            }
        }
        return nil
    }

    static func int(_ dict: [String: Any],
                    _ keys: [String]) -> Int? {
        double(dict, keys).map { Int($0) }
    }

    /// Epoch seconds, tolerating milliseconds.
    static func date(_ stamp: Double) -> Date {
        Date(timeIntervalSince1970: stamp > 10_000_000_000
             ? stamp / 1000 : stamp)
    }

    static func queryValue(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(
            withAllowedCharacters: allowed) ?? value
    }
}

/// Thumbnail cache: memory + disk, same shape as the album's.
/// The server thumbnail endpoint carries the owner token via
/// YangAPI.request; a missing thumbnail (non-media file, PC
/// has not pushed one) just leaves the icon placeholder.
enum StorageThumbCache {
    private static let memory = NSCache<NSString, UIImage>()

    private static var dir: URL {
        let base = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("storage-thumbs")
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func file(for id: String) -> URL {
        let digest = SHA256.hash(data: Data(id.utf8))
        let name = digest.map { String(format: "%02x", $0) }
            .joined()
        return dir.appendingPathComponent(name + ".jpg")
    }

    static func image(for item: StorageItem) async -> UIImage? {
        let key = item.id as NSString
        if let hit = memory.object(forKey: key) { return hit }
        let file = file(for: item.id)
        if let data = try? Data(contentsOf: file),
           let image = UIImage(data: data) {
            memory.setObject(image, forKey: key)
            return image
        }
        guard let data = try? await YangAPI.data(YangAPI.request(
            "/api/storage/thumb?id="
                + StorageParse.queryValue(item.id),
            authorized: true)),
              let image = UIImage(data: data) else {
            return nil
        }
        memory.setObject(image, forKey: key)
        if let jpeg = image.jpegData(compressionQuality: 0.8) {
            try? jpeg.write(to: file, options: .atomic)
        }
        return image
    }
}

private struct StorageCell: View {
    var item: StorageItem
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                YangTheme.aurora.opacity(0.5)
                Image(systemName: item.isVideo ? "film"
                      : item.isImage ? "photo" : "doc")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(YangTheme.accent)
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity)
            }
            if item.isVideo {
                Image(systemName: "play.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(.black.opacity(0.35), in: Circle())
                    .padding(5)
            } else if !item.isImage {
                Text(item.name)
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.35),
                                in: Capsule())
                    .padding(5)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12,
                                    style: .continuous))
        .contentShape(Rectangle())
        .task(id: item.id) {
            guard item.isImage || item.isVideo else { return }
            image = await StorageThumbCache.image(for: item)
        }
    }
}

// MARK: - 大图 / 下载

/// Full-screen original viewer. LAN-direct first (same Wi-Fi,
/// no server round-trip), server pull as the fallback: ask
/// the PC to push the file up, poll until it lands, then
/// download. The downloaded file backs both the preview and
/// the share/download sheet.
private struct StorageViewer: View {
    var item: StorageItem
    var status: StorageStatus?
    var toast: ToastCenter

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var fileURL: URL?
    @State private var loadingText = "正在打开…"
    @State private var sourceText = ""
    @State private var failed = false
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private static var session: URLSession {
        YangNet.downloadSession
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
            VStack {
                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16),
                                        in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭")
                    Text(item.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        if let fileURL { presentShare([fileURL]) }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16),
                                        in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(fileURL == nil)
                    .opacity(fileURL == nil ? 0.4 : 1)
                    .accessibilityLabel("下载或分享原图")
                }
                Spacer()
                HStack(spacing: 8) {
                    if let size = item.size {
                        Text(StorageView.sizeText(size))
                    }
                    if let date = item.date {
                        Text(StorageView.dateText(date))
                    }
                    if !sourceText.isEmpty {
                        Text(sourceText)
                    }
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .task { await load() }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder
    private var content: some View {
        if item.isVideo, let player {
            VideoPlayer(player: player)
                .ignoresSafeArea()
        } else if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(scale)
                .offset(offset)
                .gesture(zoomGesture)
                .simultaneousGesture(panGesture)
                .onTapGesture(count: 2) {
                    withAnimation(YangMotion.quick) {
                        if scale > 1 {
                            scale = 1
                            lastScale = 1
                            offset = .zero
                            lastOffset = .zero
                        } else {
                            scale = 2.5
                            lastScale = 2.5
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if failed {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.white.opacity(0.7))
                Text("打不开这个文件")
                    .foregroundStyle(.white)
                Text("电脑可能离线，或不在同一 Wi-Fi")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                Button("重试") {
                    failed = false
                    Task { await load() }
                }
                .yangGlassButton(prominent: true)
            }
        } else if fileURL != nil {
            // Downloaded non-media file: hand it to the
            // share sheet (保存到文件 / 用其他 App 打开）.
            VStack(spacing: 12) {
                Image(systemName: "doc")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white.opacity(0.8))
                Text(item.name)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button("下载 / 分享") {
                    if let fileURL { presentShare([fileURL]) }
                }
                .yangGlassButton(prominent: true)
            }
        } else {
            VStack(spacing: 12) {
                ProgressView().tint(.white)
                Text(loadingText)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(5, max(1, lastScale * value))
            }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1 {
                    offset = .zero
                    lastOffset = .zero
                }
            }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height
                        + value.translation.height)
            }
            .onEnded { _ in lastOffset = offset }
    }

    @MainActor
    private func load() async {
        guard fileURL == nil else { return }
        failed = false
        // Cached thumbnail first, original swaps in.
        if item.isImage, image == nil {
            image = await StorageThumbCache.image(for: item)
        }
        // 1) LAN-direct: snapshot status first, then a fresh
        // status only if that failed (the PC may have come
        // online / changed IP since the grid loaded).
        if let url = await tryLAN(status) {
            finish(url, source: "局域网直连")
            return
        }
        if Task.isCancelled { return }
        let fresh = await freshStatus()
        if fresh?.lanURL != status?.lanURL,
           let url = await tryLAN(fresh) {
            finish(url, source: "局域网直连")
            return
        }
        if Task.isCancelled { return }
        // 2) Server pull: PC pushes up, we poll for the file.
        loadingText = "正在让电脑上传到服务器…"
        if let url = await downloadViaPull() {
            finish(url, source: "经服务器")
            return
        }
        if Task.isCancelled { return }
        failed = image == nil
        if image != nil {
            // Thumbnail is on screen; the original failing is
            // a notice, not a dead page.
            toast.show("原图打开失败，先看缩略图")
        }
        YangAPI.diag("storage_view_failed", item.name)
    }

    @MainActor
    private func finish(_ url: URL, source: String) {
        fileURL = url
        sourceText = source
        if item.isVideo {
            player = AVPlayer(url: url)
            player?.play()
        } else if item.isImage,
                  let original = UIImage(contentsOfFile: url.path) {
            image = original
        }
        YangAPI.diag("storage_view_ok",
                     source + " " + item.name)
    }

    @MainActor
    private func tryLAN(_ candidate: StorageStatus?) async -> URL? {
        guard let lanURL = candidate?.lanURL,
              let lanToken = candidate?.lanToken else { return nil }
        loadingText = "正在从电脑直连打开…"
        return await downloadLAN(base: lanURL, token: lanToken)
    }

    private func freshStatus() async -> StorageStatus? {
        guard let object = try? await YangAPI.json(
            "/api/storage/status", authorized: true)
        else { return nil }
        return StorageStatus.parse(object)
    }

    /// GET {lan_url}/file?rel= with X-Yang-Key. Short idle
    /// timeout: on the same Wi-Fi this answers at once, and
    /// a stale address must fall through to the pull quickly.
    private func downloadLAN(base: String,
                             token: String) async -> URL? {
        var root = base.trimmingCharacters(in: .whitespaces)
        while root.hasSuffix("/") { root.removeLast() }
        if !root.contains("://") { root = "http://" + root }
        let path = root.hasSuffix("/file") ? root : root + "/file"
        guard let url = URL(string: path + "?rel="
                            + StorageParse.queryValue(item.rel))
        else { return nil }
        var request = URLRequest(url: url)
        request.setValue(token, forHTTPHeaderField: "X-Yang-Key")
        request.timeoutInterval = 8
        guard let (file, code) = try? await download(request),
              code == 200 else { return nil }
        return file
    }

    /// POST /api/storage/pull, then poll
    /// GET /api/storage/file?id= — 200 is the file itself,
    /// anything else (202/404/409…) means the PC has not
    /// finished pushing it up yet. Gives up after ~2 minutes
    /// with the retry button, never spins forever.
    @MainActor
    private func downloadViaPull() async -> URL? {
        let pull: [String: Any]
        do {
            pull = try await YangAPI.json(
                "/api/storage/pull", method: "POST",
                body: ["id": item.id, "rel": item.rel],
                authorized: true)
        } catch {
            YangAPI.diag("storage_pull_failed",
                         YangAPI.friendly(error))
            return nil
        }
        let dict = StorageParse.merged(pull)
        // Some servers answer with a ready download path.
        if let path = StorageParse.string(
            dict, ["url", "download_url", "path"]),
           let file = await downloadServerFile(path) {
            return file
        }
        // file?id= most naturally takes the item id; if the
        // pull answer minted its own task id, alternate the
        // two instead of guessing wrong for two minutes.
        var pollIDs = [item.id]
        if let pullID = StorageParse.string(
            dict, ["pull_id", "task_id", "job_id", "file_id",
                   "id"]), pullID != item.id {
            pollIDs.append(pullID)
        }
        for attempt in 0..<60 {
            if Task.isCancelled { return nil }
            if attempt > 0 {
                loadingText = "电脑正在上传…已等 \(attempt * 2) 秒"
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            var request = YangAPI.request(
                "/api/storage/file?id="
                    + StorageParse.queryValue(
                        pollIDs[attempt % pollIDs.count]),
                authorized: true)
            request.timeoutInterval = 30
            guard let (file, code) = try? await download(request)
            else { continue }
            if code == 200 { return file }
            try? FileManager.default.removeItem(at: file)
            // Auth failures will not fix themselves by waiting.
            if code == 401 || code == 403 { return nil }
        }
        return nil
    }

    private func downloadServerFile(_ path: String) async -> URL? {
        let url: URL?
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            url = URL(string: path)
        } else {
            url = YangAPI.url(path.hasPrefix("/") ? path : "/" + path)
        }
        guard let url else { return nil }
        var request = URLRequest(url: url)
        if let token = YangAPI.deviceToken {
            request.setValue("Bearer " + token,
                             forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 30
        guard let (file, code) = try? await download(request),
              code == 200 else { return nil }
        return file
    }

    /// Download to a temp file named like the original, so
    /// the share sheet and video player see a real name/type.
    private func download(
        _ request: URLRequest) async throws -> (URL, Int) {
        let (temp, response) = try await Self.session
            .download(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let safeName = item.name
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("storage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent(
            safeName.isEmpty ? "file" : safeName)
        try FileManager.default.moveItem(at: temp, to: destination)
        return (destination, code)
    }
}
