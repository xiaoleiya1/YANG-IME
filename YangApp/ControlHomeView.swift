#if YANG_REMOTE
import CryptoKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 控制端首页（模拟器样子）：顶部「连接安卓」直达画面
/// （同 WiFi 局域网直连，公网中继兜底）、安卓软件网格
/// 点开直达、安卓通知实时同步（3 秒轮询）、一键工具
/// （扫码/拍照导入相册/选图文件/剪贴板）。被控端命令：
/// app_list / open_app{pkg,package} / relay_scan{text,kind}；
/// 图片走 /api/relay/image + relay_image 命令进安卓相册。
/// 在线状态以设备列表为准（父页传入），软件列表同步
/// 失败只说同步失败，绝不反推“安卓不在线”（1.2）。
struct ControlHomeView: View {
    /// Device-list truth: an Android in the relay list is
    /// online even when app_list fails (validator / queue).
    var androidOnline: Bool
    var androidName: String
    var relayOnline: Bool
    /// Android discovered on this LAN right now: the
    /// connect entry will go direct, relay as fallback.
    var lanDirect: Bool
    /// Live session channel for the capsule label
    /// （局域网直连 / P2P直连 / 中继）; before connecting it
    /// is .relay and lanDirect predicts the LAN entry.
    var mode: RemoteSession.Mode
    /// Bumped by the parent list's pull-to-refresh so
    /// apps/notices reload too (no refresh tool button).
    var refreshTick: Int
    var onOpenAndroid: () -> Void
    var onScanRelay: () -> Void

    struct AndroidApp: Identifiable {
        var id: String { pkg }
        var pkg: String
        var name: String
        var icon: UIImage?
        var system: Bool = false
    }
    struct Notice: Identifiable {
        var id: String
        var title: String
        var body: String
        var app: String
    }

    @State private var apps: [AndroidApp] = []
    @State private var notices: [Notice] = []
    /// Transient action line (opening / tool result); the
    /// capsule falls back to the device-list state.
    @State private var status = ""
    @State private var syncingApps = true
    /// Human reason the last app sync fell back / failed.
    @State private var syncNote = ""
    @State private var appsFromCache = false
    @State private var search = ""
    @State private var openingPkg: String?
    @State private var busyTool = false
    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photoItem: PhotosPickerItem?

    private var shownApps: [AndroidApp] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || $0.pkg.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if androidOnline {
                connectButton
            }
            statusCapsule
            HStack {
                Text("安卓软件").font(.headline)
                    .foregroundStyle(YangTheme.text)
                Spacer()
                if !apps.isEmpty {
                    Text("\(apps.count) 个").font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            if apps.count > 12 {
                TextField("搜软件", text: $search)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .glassCard(radius: 16, interactive: true)
            }
            if shownApps.isEmpty {
                Text(apps.isEmpty ? emptyAppsText
                     : "没找到这个软件")
                    .font(.subheadline)
                    .foregroundStyle(YangTheme.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .glassCard(radius: YangLayout.radiusCard)
            } else {
                LazyVGrid(columns: Array(
                    repeating: GridItem(.flexible()), count: 4),
                    spacing: 14) {
                    ForEach(shownApps) { app in
                        Button { open(app) } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    if let icon = app.icon {
                                        Image(uiImage: icon)
                                            .resizable()
                                            .frame(width: 54,
                                                   height: 54)
                                            .clipShape(
                                                RoundedRectangle(
                                                    cornerRadius: 13,
                                                    style: .continuous))
                                    } else {
                                        // Cache-sourced apps:
                                        // server icon by pkg,
                                        // letter underneath.
                                        YangRemoteImage(
                                            url: YangAPI.url(
                                                "/api/icons/\(app.pkg).png"),
                                            maxPixel: 162) {
                                            RoundedRectangle(
                                                cornerRadius: 13,
                                                style: .continuous)
                                                .fill(YangTheme.aurora
                                                    .opacity(0.55))
                                                .overlay(Text(String(
                                                    app.name.prefix(1)))
                                                    .font(.headline)
                                                    .foregroundStyle(
                                                        YangTheme.text))
                                        }
                                        .frame(width: 54,
                                               height: 54)
                                        .clipShape(
                                            RoundedRectangle(
                                                cornerRadius: 13,
                                                style: .continuous))
                                    }
                                    if openingPkg == app.pkg {
                                        ProgressView()
                                            .controlSize(.small)
                                            .padding(6)
                                            .glassCapsule(
                                                interactive: false)
                                    }
                                }
                                Text(app.name).font(.caption2)
                                    .foregroundStyle(YangTheme.text)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(openingPkg != nil)
                    }
                }
                .padding(14)
                .glassCard(radius: YangLayout.radiusCard)
            }
            if !notices.isEmpty {
                Text("安卓通知").font(.headline)
                    .foregroundStyle(YangTheme.text)
                ForEach(notices.prefix(3)) { n in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.app.isEmpty ? n.title
                             : "\(n.app) · \(n.title)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YangTheme.text)
                            .lineLimit(1)
                        if !n.body.isEmpty {
                            Text(n.body).font(.caption)
                                .foregroundStyle(
                                    YangTheme.secondary)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
                    .padding(12)
                    .glassCard(radius: YangLayout.radiusRow)
                }
            }
            toolsRow
        }
        .task { await loadApps() }
        .onChange(of: androidOnline) { online in
            // Device list landed after the first sync
            // failed: retry instead of sitting empty.
            if online && apps.isEmpty && !syncingApps {
                Task { await loadApps() }
            }
        }
        .onChange(of: refreshTick) { _ in
            Task { await loadApps(); await loadNotices() }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .yangAndroidPaired)) { _ in
            status = "已配对，正在同步安卓软件…"
            Task { await loadApps(); await loadNotices() }
        }
        .task { await pollNotices() }
        .sheet(isPresented: $showCamera) {
            RelayCameraPicker { image in
                Task { await importImage(image) }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotos,
                      selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(
                        type: Data.self),
                   let image = UIImage(data: data) {
                    await importImage(image)
                } else {
                    status = "这张照片读不出来，换一张试试"
                }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $showFiles,
                      allowedContentTypes: [.image, .text,
                                            .data]) { result in
            if case .success(let url) = result {
                Task { await importFile(url) }
            }
        }
    }

    private var emptyAppsText: String {
        if syncingApps { return "正在同步安卓软件…" }
        if androidOnline {
            return syncNote.isEmpty
                ? "安卓在线，软件列表还没同步下来，下拉刷新重试"
                : "安卓在线，软件没同步下来：\(syncNote)，下拉刷新重试"
        }
        return relayOnline
            ? "暂无安卓在线，点右上角 + 输4位码配对"
            : "正在连接服务器…"
    }

    /// Capsule line: transient action first, else the
    /// device-list state (+ cache/sync note). app_list
    /// failure never downgrades an online device.
    private var capsuleText: String {
        if !status.isEmpty { return status }
        if androidOnline {
            let name = androidName.isEmpty
                ? "安卓" : androidName
            let channel: String
            switch mode {
            case .lan:
                channel = " · 局域网直连"
            case .p2p:
                channel = " · P2P直连"
            case .relay:
                channel = lanDirect
                    ? " · 局域网直连" : " · 中继"
            }
            if syncingApps && apps.isEmpty {
                return "\(name) 在线\(channel) · 同步软件中…"
            }
            if appsFromCache {
                return "\(name) 在线\(channel) · 软件为上次同步"
            }
            if !syncNote.isEmpty && apps.isEmpty {
                return "\(name) 在线\(channel) · 软件同步失败"
            }
            return "\(name) 在线\(channel)"
        }
        return relayOnline ? "安卓未连接" : "连接服务器中…"
    }

    /// Core entry, top of home: one tap into the Android
    /// picture (LAN direct on this WiFi, relay fallback).
    private var connectButton: some View {
        Button {
            YangAPI.haptic()
            onOpenAndroid()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "iphone")
                    .font(.system(size: 26, weight: .medium))
                Text("连接安卓").font(.headline)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(YangTheme.accent,
                        in: RoundedRectangle(
                            cornerRadius: YangLayout.radiusCard,
                            style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("连接安卓")
    }

    /// 顶部状态胶囊: one line, dot + state, nothing else.
    private var statusCapsule: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(androidOnline ? YangTheme.accent
                      : YangTheme.secondary)
                .frame(width: 8, height: 8)
            Text(capsuleText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(YangTheme.text)
                .lineLimit(1)
            Spacer()
            if busyTool || openingPkg != nil || syncingApps {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .glassCapsule(interactive: false)
    }

    private var toolsRow: some View {
        HStack(spacing: 10) {
            tool("qrcode.viewfinder", "扫码") { onScanRelay() }
            tool("camera.fill", "拍照导入") {
                if UIImagePickerController
                    .isSourceTypeAvailable(.camera) {
                    showCamera = true
                } else { showPhotos = true }
            }
            tool("folder.fill", "文件") { showFiles = true }
            tool("doc.on.clipboard", "剪贴板") {
                sendClipboard()
            }
        }
        .disabled(busyTool)
        .opacity(busyTool ? 0.55 : 1)
    }

    private func tool(_ icon: String, _ label: String,
                      _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(YangTheme.accent)
                Text(label).font(.caption2)
                    .foregroundStyle(YangTheme.text)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 15)
            .glassCard(radius: 16, interactive: true)
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    /// Tool result shows briefly, then the capsule
    /// returns to the device-list online state.
    private func flashStatus(_ text: String) {
        status = text
        Task {
            try? await Task.sleep(
                nanoseconds: 4_000_000_000)
            if status == text { status = "" }
        }
    }

    private func open(_ app: AndroidApp) {
        YangAPI.haptic()
        openingPkg = app.pkg
        status = "正在打开 \(app.name)…"
        Task {
            do {
                // Both spellings: server validator and
                // Android builds have each wanted one.
                _ = try await AgentControl.send(
                    ["type": "open_app", "pkg": app.pkg,
                     "package": app.pkg],
                    wait: 10)
                status = ""
            } catch {
                // Still enter the picture: the app may open
                // late, and the viewer is the truth.
                status = "打开指令已发，进入画面确认"
                YangAPI.diag("open_app_failed",
                             YangAPI.friendly(error))
            }
            openingPkg = nil
            onOpenAndroid()
        }
    }

    private func sendClipboard() {
        let text = UIPasteboard.general.string ?? ""
        guard !text.isEmpty else {
            status = "剪贴板是空的，先复制再发"; return
        }
        busyTool = true
        Task {
            do {
                // kind stays in the validator's set
                // (url/serial/qr/barcode/text); the old
                // "clipboard" kind was rejected outright.
                _ = try await AgentControl.send(
                    ["type": "relay_scan", "text": text,
                     "kind": "text"], wait: 8)
                flashStatus("剪贴板已发到安卓")
            } catch {
                status = "剪贴板没发出去："
                    + YangAPI.friendly(error)
            }
            busyTool = false
        }
    }

    /// 拍照/选图一键导入安卓相册：上传 relay 图 + 命令。
    private func importImage(_ image: UIImage) async {
        busyTool = true
        status = "正在导入安卓相册…"
        defer { busyTool = false }
        do {
            guard let jpeg = Self.jpeg(image) else {
                status = "这张图片处理失败，换一张试试"; return
            }
            let sha = SHA256.hash(data: jpeg)
                .map { String(format: "%02x", $0) }.joined()
            var request = YangAPI.request(
                "/api/relay/image", method: "POST",
                authorized: true)
            request.setValue("image/jpeg",
                             forHTTPHeaderField: "Content-Type")
            request.setValue(sha,
                             forHTTPHeaderField: "X-Relay-Sha256")
            request.httpBody = jpeg
            request.timeoutInterval = 60
            let data = try await YangAPI.data(request)
            guard let object = try JSONSerialization
                    .jsonObject(with: data) as? [String: Any],
                  let imageID = object["image_id"] as? String
            else {
                status = "服务器没收下图片，请重试"; return
            }
            let view = try await YangAPI.json(
                "/api/agent/command?wait=10", method: "POST",
                body: ["type": "relay_image",
                       "image_id": imageID,
                       "sha256": sha, "size": jpeg.count],
                authorized: true)
            status = view["status"] as? String == "done"
                ? "已导入安卓相册（Pictures/YANG扫码）"
                : "已排队，安卓上线后自动进相册"
            YangAPI.diag("control_import_image",
                         "size=\(jpeg.count)")
        } catch {
            status = "导入失败：" + YangAPI.friendly(error)
        }
    }

    private func importFile(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        guard let data = try? Data(contentsOf: url) else {
            status = "这个文件读不出来"; return
        }
        if let image = UIImage(data: data) {
            await importImage(image)
            return
        }
        if data.count <= 200_000,
           let text = String(data: data, encoding: .utf8),
           !text.isEmpty {
            busyTool = true
            do {
                _ = try await AgentControl.send(
                    ["type": "relay_scan", "text": text,
                     "kind": "text"], wait: 8)
                flashStatus(
                    "文件文字已发到安卓（\(url.lastPathComponent)）")
            } catch {
                status = "文件没发出去："
                    + YangAPI.friendly(error)
            }
            busyTool = false
        } else {
            status = "这个文件暂时发不了，先发图片或文字文件"
        }
    }

    private static func jpeg(_ image: UIImage) -> Data? {
        let longEdge = max(image.size.width, image.size.height)
        var target = image
        if longEdge > 1600 {
            let scale = 1600 / longEdge
            let size = CGSize(
                width: image.size.width * scale,
                height: image.size.height * scale)
            target = UIGraphicsImageRenderer(size: size)
                .image { _ in
                    image.draw(in: CGRect(origin: .zero,
                                          size: size))
                }
        }
        var quality: CGFloat = 0.82
        var data = target.jpegData(compressionQuality: quality)
        while let current = data,
              current.count > 7_500_000, quality > 0.3 {
            quality -= 0.15
            data = target.jpegData(compressionQuality: quality)
        }
        return data
    }

    // MARK: - Load / realtime notices

    /// Live app_list first; on any failure (validator
    /// rejection, queue timeout, empty reply) fall back
    /// to the server's last-synced /api/android/apps
    /// cache so the grid is never empty while the phone
    /// is online. The reason stays in human words.
    private func loadApps() async {
        syncingApps = true
        defer { syncingApps = false }
        var failure = ""
        do {
            let view = try await AgentControl.send(
                ["type": "app_list"], wait: 12)
            let live = Self.parseApps(view)
            if !live.isEmpty {
                apps = live
                appsFromCache = false
                syncNote = ""
                if status.hasPrefix("已配对") { status = "" }
                return
            }
            failure = "安卓没返回软件列表"
        } catch {
            failure = Self.humanSyncError(error)
            YangAPI.diag("app_list_failed",
                         YangAPI.friendly(error))
        }
        // Cache fallback: same endpoint the notify page
        // reads; icons come from /api/icons/<pkg>.png.
        if let cached = await loadCachedApps(),
           !cached.isEmpty {
            apps = cached
            appsFromCache = true
            syncNote = failure
            YangAPI.diag("app_list_cache_fallback",
                         "count=\(cached.count) \(failure)")
            return
        }
        syncNote = failure
        if !apps.isEmpty {
            // Keep the grid we already have; only the
            // note changes.
            appsFromCache = true
        }
    }

    private func loadCachedApps() async -> [AndroidApp]? {
        guard let object = try? await YangAPI.json(
            "/api/android/apps", authorized: true)
        else { return nil }
        let parsed = Self.parseApps(object)
        guard !parsed.isEmpty else { return nil }
        // Cache mixes system apps in; the home grid is
        // the user's apps when any are marked non-system.
        let user = parsed.filter { !$0.system }
        return user.isEmpty ? parsed : user
    }

    /// Accepts every shape seen: result.apps / result.items
    /// / apps / items, pkg|package|package_name, icon
    /// base64 or none (icon URL derived from pkg).
    private static func parseApps(
        _ object: [String: Any]) -> [AndroidApp] {
        let result = object["result"] as? [String: Any]
        let list = (result?["apps"] as? [[String: Any]])
            ?? (result?["items"] as? [[String: Any]])
            ?? (object["apps"] as? [[String: Any]])
            ?? (object["items"] as? [[String: Any]])
            ?? []
        var seen = Set<String>()
        return list.compactMap { item -> AndroidApp? in
            guard let pkg = (item["pkg"] as? String)
                    ?? (item["package"] as? String)
                    ?? (item["package_name"] as? String),
                  !pkg.isEmpty, seen.insert(pkg).inserted
            else { return nil }
            var icon: UIImage?
            if let b64 = (item["icon_base64"]
                          ?? item["icon"]) as? String,
               let data = Data(base64Encoded: b64) {
                icon = UIImage(data: data)
            }
            return AndroidApp(
                pkg: pkg,
                name: (item["name"] as? String)
                    ?? (item["label"] as? String) ?? pkg,
                icon: icon,
                system: item["system"] as? Bool == true)
        }
        .sorted { $0.name < $1.name }
    }

    /// Validator/queue errors in human words; the raw
    /// text still goes to diagnostics.
    private static func humanSyncError(
        _ error: Swift.Error) -> String {
        let raw = YangAPI.friendly(error)
        let low = raw.lowercased()
        if low.contains("pkg") || low.contains("package")
            || low.contains("app_list")
            || low.contains("invalid")
            || low.contains("unknown")
            || low.contains("不支持") {
            return "服务器还没认这个同步指令"
        }
        if raw.contains("无响应") || low.contains("timeout")
            || raw.contains("超时") {
            return "安卓没及时回话"
        }
        return raw
    }

    private func pollNotices() async {
        while !Task.isCancelled {
            await loadNotices()
            // 3s (was 8s): notices feel realtime; the
            // smaller page keeps each poll light.
            try? await Task.sleep(
                nanoseconds: 3_000_000_000)
        }
    }

    private func loadNotices() async {
        guard let view = try? await YangAPI.json(
            "/api/remote/notifications/history?limit=12",
            authorized: true),
           let items = (view["items"] ?? view["notifications"])
               as? [[String: Any]] else { return }
        let mapped = items.compactMap { item -> Notice? in
            let source = item["source"] as? String ?? ""
            let pkg = item["pkg"] as? String
            guard source.contains("android") || pkg != nil
            else { return nil }
            let rawID = item["id"] as? String
                ?? (item["at"] as? NSNumber).map {
                    "\($0.intValue)-\(item["title"] as? String ?? "")"
                } ?? UUID().uuidString
            return Notice(
                id: rawID,
                title: item["title"] as? String ?? "通知",
                body: item["body"] as? String
                    ?? item["text"] as? String ?? "",
                app: item["app"] as? String
                    ?? item["app_name"] as? String ?? "")
        }
        let signature = mapped.map {
            "\($0.id)|\($0.title)|\($0.body)"
        }
        if signature != notices.map({
            "\($0.id)|\($0.title)|\($0.body)"
        }) {
            notices = mapped
        }
    }
}
#endif
