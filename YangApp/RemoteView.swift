import SwiftUI
import UIKit

/// Native remote control: one merged online-device list (relay +
/// LAN-discovered, direct connection preferred when a device is on
/// this network), password-free owner connect, JPEG frame viewer
/// with mouse-mode control, Android nav keys, share links, the device
/// area (pairing state, Android forwarding settings, icons
/// & push records), and the First live-status capsule — all
/// native, no web admin. One remote picture only: the stream
/// switch lives on the device card (off = no traffic) and in
/// the viewer's side capsule, alongside unlock (2026-12-15).
/// Bark tap on a forwarded Android notification:
/// <scheme>://remote?nid=<id>&pkg=<package> lands here
/// (yang:// in full, yangremote:// in the single); the
/// remote page auto-connects the Android picture while the
/// phone replays the original notification tap (2026-12-18).
enum PendingRemoteNotification {
    static var nid: String?
    static var pkg: String?
    static var autoConnect = false
}

/// Fullscreen state lifted to the app shell: ContentView
/// owns the root `.statusBarHidden` (its immersive
/// setting would otherwise fight the viewer's) and the
/// page `.clipped()` that must not cut the fullscreen
/// picture, so it needs to know. The viewer is the only
/// writer; it resets this on exit and on disappear.
final class RemoteFullscreenState: ObservableObject {
    static let shared = RemoteFullscreenState()
    @Published var isFullscreen = false
    private init() {}
}

struct RemoteView: View {
    /// Full app passes onBack (return home); the remote
    /// single is a root page: no back, gear opens its own
    /// settings. The viewer's chevron is internal (back to
    /// the device list) and stays.
    var onBack: (() -> Void)? = nil
    var onOpenSettings: () -> Void = {}

    @StateObject private var session = RemoteSession()
    @StateObject private var toast = ToastCenter()
    @ObservedObject private var lan = LANManager.shared
    @State private var unlocked: Bool?
    @State private var sheet: Sheet?
    @State private var showScanRelay = false
    @State private var showPairCode = false
    @State private var uploadingDiag = false
    /// Pull-to-refresh counter handed to ControlHomeView
    /// so its apps/notices reload with the device list.
    @State private var controlRefreshTick = 0
    @State private var lanTarget: LANManager.Device?
    @State private var lanCode = ""
    @State private var shares: [RemoteShare] = []
    @State private var remarks: [String: String] =
        UserDefaults.standard.dictionary(
            forKey: "yang-device-remarks") as? [String: String] ?? [:]
    @State private var remarkTarget: RemoteSession.Device?
    @State private var remarkText = ""
    @Namespace private var glassNamespace

    private enum Sheet: Identifiable {
        case share(RemoteSession.Device)
        var id: String {
            switch self {
            case .share(let device): return "share-" + device.id
            }
        }
    }

    struct RemoteShare: Identifiable {
        var id: String
        var deviceName: String
        var expiresAt: Double
        var url: String?
        var password: String?
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.connected == nil && session.connectingName == nil {
                NativePageHeader(title: YangFlavor.current == .remote ? "YANG控制端" : "远程控制", onBack: onBack) {
                    HStack(spacing: 8) {
                        Text(!session.relayOnline && onlineCount == 0
                             ? "连接中…"
                             : onlineCount > 0
                                 ? "\(onlineCount) 台在线"
                                 : "暂无设备")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(YangTheme.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .glassCapsule(interactive: false)
                        Button { showPairCode = true } label: {
                            Image(systemName: "plus")
                                .font(.body.weight(.semibold))
                                .padding(9).glassCapsule()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("添加安卓设备")
                        settingsButton
                    }
                }
            }
            Group {
                if unlocked == nil {
                    Spacer()
                    ProgressView().tint(YangTheme.secondary)
                    Spacer()
                } else if unlocked == false,
                          YangFlavor.current != .remote {
                    AuthGateView(title: "远程控制") {
                        unlocked = true
                        start()
                    }
                } else if session.connected != nil
                            || session.connectingName != nil {
                    RemoteViewer(session: session, toast: toast)
                } else {
                    deviceList
                }
            }
        }
        .toastOverlay(toast)
        .onAppear { LANManager.shared.startBrowsing() }
        .onChange(of: session.devices) { _ in
            openPendingNotification()
        }
        .task { openPendingNotification() }
        .onChange(of: unlocked) { _ in
            openPendingNotification()
        }
        .task {
            guard unlocked == nil else { return }
            let ok = await YangAPI.ensureSession()
            // 控制端免密码: 打开直达设备/软件列表, 配对
            // 靠安卓显示的 4 位码 (物理凭证), 不设密码页.
            if YangFlavor.current == .remote {
                unlocked = true
                start()
                if !ok {
                    YangAPI.diag("remote_no_session_direct")
                }
            } else {
                unlocked = ok
                if ok { start() }
            }
        }
        .onDisappear { session.stop() }
        .onChange(of: session.message) { message in
            if let message {
                toast.show(message)
                YangAPI.diag("remote_message", message)
                session.message = nil
            }
        }
        .onChange(of: session.connected) { device in
            if let device {
                OngoingStore.shared.set(
                    id: "streaming", title: "远程投屏",
                    detail: DeviceName.pretty(device.name),
                    priority: 60,
                    route: "remote")
            } else {
                OngoingStore.shared.end(id: "streaming")
            }
        }
        #if YANG_REMOTE
        .sheet(isPresented: $showScanRelay) {
            RelayView(onBack: { showScanRelay = false })
                .yangThemeScheme()
        }
        #endif
        .sheet(isPresented: $showPairCode) {
            PairCodeSheet { code, remark in
                await submitPairCode(code: code, remark: remark)
            }
            .yangThemeScheme()
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .share(let device):
                ShareLinkSheet(
                    device: device, toast: toast,
                    existing: shares,
                    onRevoke: { share in
                        Task { await revokeShare(share) }
                    }) {
                    Task { await loadShares() }
                }
                .yangThemeScheme()
            }
        }
        .alert("局域网直连",
               isPresented: Binding(
                get: { lanTarget != nil },
                set: { if !$0 { lanTarget = nil } }),
               presenting: lanTarget) { device in
            TextField("访问密码（可留空）", text: $lanCode)
            Button("取消", role: .cancel) { lanCode = "" }
            Button("直连") {
                session.connectLAN(device, code: lanCode)
                lanCode = ""
            }
        } message: { device in
            Text("\(DeviceName.pretty(device.name)) · \(device.host)，不走服务器。输入被控端访问密码，没有设置则直接连接。")
        }
    }

    /// 1.0: Android notification taps no longer auto-
    /// connect anything; clear the pending marker and
    /// leave the Windows device list on screen.
    private func openPendingNotification() {
        PendingRemoteNotification.nid = nil
        PendingRemoteNotification.pkg = nil
        PendingRemoteNotification.autoConnect = false
    }

    private func start() {
        session.startRelay()
        Task { await loadShares() }
    }

    /// Code pairing: no password, no Face ID. The 4-digit
    /// code shown on the Android phone is the physical
    /// credential; an unpaired control app sends
    /// app=remote and the server mints its iOS token in
    /// the same reply (ios_token). Returns nil on success,
    /// else the inline sheet error (human words).
    private func submitPairCode(code: String,
                                remark: String) async -> String? {
        do {
            let body: [String: Any] = [
                "code": code, "remark": remark,
                "app": YangFlavor.current.rawValue,
                "bundle_id":
                    Bundle.main.bundleIdentifier ?? "",
                "name": UIDevice.current.name,
                "model": UIDevice.current.model]
            // POST /api/pair/code. Older servers only know the
            // approve-code spelling: fall back on a bare
            // route 404 only -- a wrong code also 404s,
            // with its own message, and must not be
            // retried (it would double-count the failure).
            let object: [String: Any]
            do {
                // Remote single must use its namespace form:
                // the legacy path is scope-denied (403) for a
                // paired remote token, while unauthenticated
                // pairing passes through the namespace.
                object = try await YangAPI.json(
                    YangFlavor.current == .remote
                        ? "/api/remote/pair/code"
                        : "/api/pair/code",
                    method: "POST",
                    body: body, authorized: true)
            } catch let error as YangAPI.APIError
                        where error.status == 404
                            && error.message == "not found" {
                object = try await YangAPI.json(
                    YangFlavor.current == .remote
                        ? "/api/remote/pair/approve-code"
                        : "/api/device/pair-request/approve-code",
                    method: "POST",
                    body: body, authorized: true)
            }
            if let iosToken = object["ios_token"] as? String,
               !iosToken.isEmpty {
                YangAPI.saveDeviceToken(iosToken)
                unlocked = true
            }
            savePairRemark(remark, response: object)
            session.restartRelay()
            Task { await loadShares() }
            NotificationCenter.default.post(
                name: .yangAndroidPaired, object: nil)
            toast.show(remark.isEmpty
                       ? "已配对" : "已配对 · " + remark)
            YangAPI.diag("pair_code_approved")
            return nil
        } catch {
            var message = YangAPI.friendly(error)
            if let api = error as? YangAPI.APIError {
                switch api.status {
                case 401:
                    message = "还没配对上：先在安卓被控端点「请求配对」，再输它显示的4位码"
                case 404:
                    message = "配对码不正确或已过期，在安卓上重新点「请求配对」再输新码"
                case 403:
                    message = "配对通道被拦下了，去设置里点「一键上传诊断」后告诉 First"
                case 429:
                    message = "输错太多次了，等几分钟再试"
                default:
                    if message == "unauthorized"
                        || message == "未授权" {
                        message = "还没配对上：先在安卓被控端点「请求配对」，再输它显示的4位码"
                    }
                }
            }
            YangAPI.diag("pair_code_failed", message)
            toast.show("配对失败：" + message)
            return message
        }
    }

    private var hasAndroidDevice: Bool {
        session.devices.contains { $0.kind == "android" }
    }

    /// One-tap diagnostics from the home list (also in
    /// settings): uploads the local log, toast in human
    /// words either way, never silent.
    private func uploadDiagnostics() {
        guard !uploadingDiag else { return }
        uploadingDiag = true
        toast.show("正在上传诊断…")
        Task {
            do {
                let count = try await DiagLog.upload()
                toast.show(count == 0
                    ? "暂无诊断记录"
                    : "诊断已上传（\(count) 条），告诉 First 即可排查")
            } catch {
                toast.show("诊断上传失败："
                    + YangAPI.friendly(error)
                    + "（配对成功后才能上传）")
                YangAPI.diag("remote_diag_upload_failed",
                             YangAPI.friendly(error))
            }
            uploadingDiag = false
        }
    }

    /// Remark from code pairing, stored under every identity
    /// the response offers (device_id first, name/model as
    /// fallbacks) so the device card finds it even if the
    /// relay id differs from the pairing response. The
    /// remark also went to the server in the request body.
    private func savePairRemark(_ remark: String,
                                response: [String: Any]) {
        guard !remark.isEmpty else { return }
        let nested = response["device"] as? [String: Any] ?? [:]
        func value(_ keys: [String]) -> String? {
            for key in keys {
                for source in [response, nested] {
                    if let text = (source[key] as? String)?
                        .trimmingCharacters(in: .whitespaces),
                       !text.isEmpty {
                        return text
                    }
                }
            }
            return nil
        }
        let keys = [value(["device_id", "deviceId", "id"]),
                    value(["name"]),
                    value(["model"])].compactMap { $0 }
        guard !keys.isEmpty else { return }
        for key in keys { remarks[key] = remark }
        UserDefaults.standard.set(
            remarks, forKey: "yang-device-remarks")
    }

    /// Card remark: device_id key first, name/model fallback
    /// keys (from code pairing) after it.
    private func remark(for device: RemoteSession.Device)
        -> String? {
        remark(keys: [device.id, device.name])
    }

    private func remark(for device: LANManager.Device)
        -> String? {
        remark(keys: [device.deviceId, device.name])
    }

    private func remark(keys: [String?]) -> String? {
        for key in keys {
            if let key, let text = remarks[key],
               !text.isEmpty {
                return text
            }
        }
        return nil
    }

    /// Single-app settings entry (8.1): the gear lives in
    /// this page's own header, never floating. The full app
    /// reaches settings from home, so no gear (and no dead
    /// button) there.
    @ViewBuilder
    private var settingsButton: some View {
        if !YangFlavor.current.isFull {
            NativeSettingsGearButton(action: onOpenSettings)
        }
    }

    // MARK: - Device list

    /// LAN-discovered devices with no relay twin: still online
    /// devices, shown in the same list instead of a second section.
    private var lanOnlyDevices: [LANManager.Device] {
        // A LAN twin merges into its relay card: matched by
        // device_id, or by unique kind+name when the id changed
        // (client update / re-registration) — never shown twice.
        lan.discovered.filter { lanDevice in
            !session.devices.contains {
                lanMatch(for: $0)?.id == lanDevice.id
            }
        }
    }

    private var onlineCount: Int {
        session.devices.count + lanOnlyDevices.count
    }

    /// Relay devices, LAN-direct ones first (stable within each group).
    private var sortedDevices: [RemoteSession.Device] {
        session.devices.enumerated()
            .sorted {
                let a = lanMatch(for: $0.element) != nil
                let b = lanMatch(for: $1.element) != nil
                return a == b ? $0.offset < $1.offset : a
            }
            .map(\.element)
    }

    private var deviceList: some View {
        List {
            if !hasAndroidDevice {
                Button { showPairCode = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 30))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("添加安卓设备")
                                .font(.headline)
                            Text("安卓被控端点「请求配对」，输它显示的4位码，一键连接")
                                .font(.caption)
                                .opacity(0.85)
                                .multilineTextAlignment(.leading)
                        }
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
                .accessibilityLabel("添加安卓设备")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(
                    top: 6, leading: YangLayout.margin,
                    bottom: 6, trailing: YangLayout.margin))
            }
            #if YANG_REMOTE
            ControlHomeView(
                // LAN discovery counts as online too: same
                // Wi-Fi direct must work even if relay lags.
                androidOnline: session.devices.contains {
                    $0.kind == "android"
                } || lan.discovered.contains { $0.isAndroid },
                androidName: session.devices.first {
                    $0.kind == "android"
                }.map { DeviceName.pretty($0.name) }
                    ?? lan.discovered.first { $0.isAndroid }
                        .map { DeviceName.pretty($0.name) }
                    ?? "",
                relayOnline: session.relayOnline,
                lanDirect: lan.discovered.contains {
                    $0.isAndroid
                },
                mode: session.mode,
                refreshTick: controlRefreshTick,
                onOpenAndroid: {
                    // 连接安卓 / 点软件直达画面: same WiFi
                    // goes LAN direct (relay fallback inside
                    // connectLANAndroid), off-LAN goes relay.
                    // Device list may lag a beat behind
                    // open_app; retry briefly instead of
                    // silently staying on the list.
                    Task {
                        for _ in 0..<10 {
                            if let android = session.devices
                                .first(where: {
                                    $0.kind == "android"
                                }) {
                                if let direct = lanMatch(
                                    for: android) {
                                    connectDirect(
                                        direct,
                                        relayDeviceId: android.id)
                                } else {
                                    session.connect(to: android)
                                }
                                return
                            }
                            // Relay list lagging/offline but
                            // the phone is on this WiFi: go
                            // direct without waiting it out.
                            let lanAndroids = lan.discovered
                                .filter { $0.isAndroid }
                            if lanAndroids.count == 1,
                               let direct = lanAndroids.first {
                                connectDirect(direct)
                                return
                            }
                            session.refreshDevices()
                            try? await Task.sleep(
                                nanoseconds: 600_000_000)
                        }
                        toast.show("安卓画面还没连上，下拉刷新后再点「连接安卓」")
                    }
                },
                onScanRelay: { showScanRelay = true })
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(
                    top: 6, leading: YangLayout.margin,
                    bottom: 6, trailing: YangLayout.margin))
            #endif
            // Remote single is an Android-only project:
            // home keeps 添加/连接/软件/通知/工具 only —
            // no device cards, no diagnostics button
            // (settings keeps diagnostics). Full app
            // keeps the whole device list below.
            if YangFlavor.current != .remote {
                if onlineCount == 0 {
                    Text(session.relayOnline
                         ? "暂无设备在线，电脑或安卓打开 YANG 后会自动出现"
                         : "正在连接…")
                        .font(.subheadline)
                        .foregroundStyle(YangTheme.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(sortedDevices) { device in
                    deviceCard(device)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: 6, leading: YangLayout.margin,
                            bottom: 6, trailing: YangLayout.margin))
                        .swipeActions(edge: .trailing) {
                            Button {
                                remarkTarget = device
                                remarkText = remark(for: device) ?? ""
                            } label: { Label("备注", systemImage: "pencil") }
                            Button { sheet = .share(device) } label: {
                                Label("分享", systemImage: "square.and.arrow.up")
                            }.tint(YangTheme.accent)
                        }
                }
                ForEach(lanOnlyDevices) { device in
                    lanDeviceCard(device)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: 6, leading: YangLayout.margin,
                            bottom: 6, trailing: YangLayout.margin))
                        .swipeActions(edge: .trailing) {
                        }
                }
                Button { uploadDiagnostics() } label: {
                    HStack(spacing: 10) {
                        if uploadingDiag {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "stethoscope")
                                .foregroundStyle(YangTheme.accent)
                        }
                        Text(uploadingDiag ? "正在上传诊断…" : "一键上传诊断")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(YangTheme.text)
                        Spacer()
                    }
                    .padding(14)
                    .glassCard(radius: YangLayout.radiusRow,
                               interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(uploadingDiag)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(
                    top: 6, leading: YangLayout.margin,
                    bottom: 12, trailing: YangLayout.margin))
            }
            // Devices only (5.0): 分享/备注/安卓控制 live
            // in the left-swipe actions; existing share
            // links are managed inside the share sheet.
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable {
            session.retryRelay()
            if lan.unavailable { lan.restartBrowsing() }
            controlRefreshTick += 1
            await loadShares()
        }
        .alert("设备备注", isPresented: Binding(
            get: { remarkTarget != nil },
            set: { if !$0 { remarkTarget = nil } }),
            presenting: remarkTarget) { device in
            TextField("备注名", text: $remarkText)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let text = remarkText.trimmingCharacters(
                    in: .whitespaces)
                if text.isEmpty {
                    // Clear the fallback key too, or the old
                    // remark resurrects through it.
                    remarks[device.id] = nil
                    remarks[device.name] = nil
                } else {
                    remarks[device.id] = text
                    if remarks[device.name] != nil {
                        remarks[device.name] = text
                    }
                }
                UserDefaults.standard.set(
                    remarks, forKey: "yang-device-remarks")
            }
        }
    }

    private func deviceIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(YangTheme.accent)
            .frame(width: 44, height: 44)
            .background(YangTheme.aurora.opacity(0.5),
                        in: RoundedRectangle(cornerRadius: 12,
                                             style: .continuous))
    }

    /// Direct connection entry shared by both card kinds: Android
    /// goes straight in (ticket + consent, relay fallback), Windows
    /// asks for its access code first (may be empty).
    private func connectDirect(_ device: LANManager.Device,
                               relayDeviceId: String? = nil) {
        if device.isAndroid {
            session.connectLANAndroid(
                device, relayDeviceId: relayDeviceId)
        } else {
            lanTarget = device
        }
    }

    private func deviceCard(_ device: RemoteSession.Device) -> some View {
        let direct = lanMatch(for: device)
        return HStack(spacing: 12) {
            deviceIcon(device.kind == "android" ? "iphone" : "display")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(remark(for: device)
                         ?? DeviceName.pretty(device.name))
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                        .lineLimit(1)
                    
                }
                HStack(spacing: 5) {
                    Circle()
                        .fill(YangTheme.accent)
                        .frame(width: 7, height: 7)
                    Text(deviceSubtitle(device,
                                        direct: direct != nil))
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(YangTheme.secondary)
        }
        .padding(16)
        .glassCard(radius: YangLayout.radiusCard, interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: YangLayout.radiusCard))
        .onTapGesture {
            YangAPI.haptic()
            if let direct {
                connectDirect(direct, relayDeviceId: device.id)
            } else {
                session.connect(to: device)
            }
        }
        .yangGlassID("device-" + device.id, in: glassNamespace)
    }

    /// Online only on the LAN (not on the relay): same card, same
    /// list, direct connection on tap.
    private func lanDeviceCard(_ device: LANManager.Device) -> some View {
        Button {
            YangAPI.haptic()
            connectDirect(device)
        } label: {
            HStack(spacing: 12) {
                deviceIcon(device.isAndroid ? "iphone" : "display")
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(remark(for: device)
                             ?? DeviceName.pretty(device.name))
                            .font(.headline)
                            .foregroundStyle(YangTheme.text)
                            .lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        Circle()
                            .fill(YangTheme.accent)
                            .frame(width: 7, height: 7)
                        Text((device.isAndroid
                              ? "安卓 · 局域网直连"
                              : "Windows · 局域网直连")
                             + " · " + device.host)
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(16)
            .glassCard(radius: YangLayout.radiusCard, interactive: true)
        }
        .buttonStyle(.plain)
        .yangGlassID("lan-" + device.id, in: glassNamespace)
    }

    /// LAN-discovered twin of a relay device — recognition
    /// prefers the direct channel: a matched Android is one
    /// card that connects direct on this LAN, never a
    /// second relay card for the same phone.
    /// Match order: device_id in the Bonjour TXT record;
    /// a unique kind+name pair; finally, for Android, a
    /// unique relay Android + unique LAN Android are the
    /// same phone even when id and name both drifted
    /// (re-registration / model-vs-remark naming).
    private func lanMatch(
        for device: RemoteSession.Device
    ) -> LANManager.Device? {
        if let byId = lan.discovered.first(where: {
            $0.deviceId != nil && $0.deviceId == device.id
        }) { return byId }
        let name = device.name.trimmingCharacters(
            in: .whitespaces).lowercased()
        let relayTwins = session.devices.filter {
            $0.kind == device.kind
                && $0.name.trimmingCharacters(
                    in: .whitespaces).lowercased() == name
        }
        let lanTwins = lan.discovered.filter {
            $0.kind == device.kind
                && $0.name.trimmingCharacters(
                    in: .whitespaces).lowercased() == name
        }
        if relayTwins.count == 1, lanTwins.count == 1 {
            return lanTwins.first
        }
        guard device.kind == "android" else { return nil }
        let relayAndroids = session.devices.filter {
            $0.kind == "android"
        }
        let lanAndroids = lan.discovered.filter { $0.isAndroid }
        guard relayAndroids.count == 1,
              relayAndroids.first?.id == device.id,
              lanAndroids.count == 1
        else { return nil }
        return lanAndroids.first
    }

    private func deviceSubtitle(
        _ device: RemoteSession.Device,
        direct: Bool) -> String {
        // Live channel, labelled by what will actually
        // carry control: on this LAN = 局域网直连 (Android
        // and Windows alike), off-LAN = 中继.
        let channel = direct ? "局域网直连" : "中继"
        var parts = [device.kindLabel, channel,
                     device.stateLabel]
        if let w = device.screenW, let h = device.screenH, w > 0 {
            parts.append("\(w)×\(h)")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Data

    private func loadShares() async {
        // Unpaired control app: no token yet, share links
        // cannot load; stay silent instead of an error toast
        // on first open (pairing is the only next step).
        guard YangAPI.deviceToken != nil else { return }
        let object: [String: Any]
        do {
            object = try await YangAPI.json(
                "/api/remote/shares", authorized: true)
        } catch {
            // Silent failure made existing share links look
            // like they had vanished.
            toast.show("分享链接读取失败："
                       + YangAPI.friendly(error))
            YangAPI.diag("remote_shares_load_failed",
                         YangAPI.friendly(error))
            return
        }
        guard let items = object["items"] as? [[String: Any]]
        else { return }
        shares = items.compactMap { item in
            guard let id = item["id"] as? String else { return nil }
            return RemoteShare(
                id: id,
                deviceName: item["device_name"] as? String
                    ?? item["device_id"] as? String ?? "设备",
                expiresAt: (item["expires_at"] as? NSNumber)?
                    .doubleValue ?? 0,
                url: item["url"] as? String,
                password: item["password"] as? String)
        }
    }

    private func revokeShare(_ share: RemoteShare) async {
        do {
            _ = try await YangAPI.json("/api/remote/share/revoke",
                                       method: "POST",
                                       body: ["id": share.id],
                                       authorized: true)
            toast.show("已撤销")
            YangAPI.diag("remote_share_revoked")
        } catch {
            toast.show("撤销失败：" + YangAPI.friendly(error))
            YangAPI.diag("remote_share_revoke_failed",
                         YangAPI.friendly(error))
        }
        await loadShares()
    }

    static func dateText(_ at: Double) -> String {
        guard at > 0 else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: at))
    }
}

// MARK: - Code pairing sheet

/// Four-digit code pairing, opened from the header +
/// button or the big 添加安卓设备 button: code + optional
/// remark, no password/Face ID, inline human error so a
/// wrong/expired code can be corrected in place.
private struct PairCodeSheet: View {
    /// Returns nil on success, else the error to show inline.
    var onSubmit: (String, String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var remark = ""
    @State private var busy = false
    @State private var errorText: String?
    @FocusState private var codeFocused: Bool

    var body: some View {
        ZStack {
            YangBackground()
            VStack(spacing: 14) {
                header
                card
                Button {
                    submit()
                } label: {
                    Text(busy ? "配对中…" : "一键配对")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .disabled(busy || code.count != 4)
                .opacity(code.count == 4 && !busy ? 1 : 0.55)
                .yangGlassButton(prominent: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, YangLayout.margin)
            .padding(.top, 18)
            .padding(.bottom, 20)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(YangTheme.text)
        .tint(YangTheme.accent)
        .presentationDetents([.height(392)])
        .presentationDragIndicator(.visible)
        .onAppear {
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.35) {
                codeFocused = true
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(YangTheme.accent)
                .frame(width: 48, height: 48)
                .glassCard(radius: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text("输码配对")
                    .font(.title3.weight(.bold))
                Text("输安卓显示的4位码 · 免密码")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(YangTheme.secondary)
            }
            Spacer()
            Button("取消") { dismiss() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .glassCapsule()
                .buttonStyle(.plain)
                .disabled(busy)
        }
    }

    private var card: some View {
        VStack(spacing: 12) {
            TextField("四位配对码", text: $code)
                .keyboardType(.numberPad)
                .font(.system(size: 30, weight: .semibold,
                              design: .monospaced))
                .multilineTextAlignment(.center)
                .focused($codeFocused)
                .onChange(of: code) { value in
                    let digits = value.filter {
                        "0123456789".contains($0)
                    }
                    let clipped = String(digits.prefix(4))
                    if clipped != value { code = clipped }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassCard(radius: YangLayout.radiusRow)
            TextField("备注（可选）", text: $remark)
                .font(.subheadline)
                .submitLabel(.done)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassCard(radius: YangLayout.radiusRow)
            Text("先在安卓被控端点「请求配对」，再输它显示的4位码；备注会显示在设备列表。")
                .font(.caption)
                .foregroundStyle(YangTheme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let errorText {
                Text(errorText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
            }
        }
        .padding(16)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private func submit() {
        guard code.count == 4, !busy else { return }
        busy = true
        errorText = nil
        let code = code
        let remark = remark.trimmingCharacters(
            in: .whitespaces)
        Task {
            let error = await onSubmit(code, remark)
            busy = false
            if let error {
                errorText = error
            } else {
                dismiss()
            }
        }
    }
}

// MARK: - Viewer

/// Frame viewer, mouse mode only (2026-12-17, like Microsoft
/// Remote Desktop): one finger slides the pointer, tap = left
/// click, long press = right click, long-press-then-move =
/// drag (button held), two fingers scroll, pinch zooms the
/// picture. No touch/mouse toggle. Android keeps its native
/// tap / swipe / long-press. The picture is always
/// aspect-FIT, never stretched and never cropped: the
/// whole desktop stays visible (taskbar included) and
/// touches an edge on at least one axis. Normal mode
/// chrome is one info bar in its own strip under the
/// status bar (在线 / 延迟 / 帧率 / 通道 + X disconnect,
/// never over the picture); the picture centres in the
/// area below it on a dark backdrop, so any letterbox
/// reads as part of the viewer, not page background.
/// Android controls live in the right rail, Windows
/// controls in a right-edge slide-in icon rail.
/// Fullscreen drops the bar and the status bar and fits
/// the picture to the whole physical display.
/// The keyboard button expands a modifier row
/// (esc/shift/ctrl/alt/del/tab) above the system keyboard;
/// shift/ctrl/alt are sticky and combine with the next key.
/// Rotating the phone asks the controlled Windows machine
/// to switch its display resolution to the picture area's
/// aspect (long edge 1024, ratio clamped to phone-like
/// 0.45...2.2), so the desktop itself adapts to portrait /
/// landscape instead of letterboxing a 16:9 frame; if the
/// controlled end refuses the mode, aspect-fit still shows
/// the whole frame. Coordinates sent to the device are
/// normalized 0...1 against the picture, zoom or not.
private struct RemoteViewer: View {
    @ObservedObject var session: RemoteSession
    var toast: ToastCenter

    @State private var showSideChrome = false
    /// Fullscreen: picture aspect-FITs the whole
    /// physical display (whole desktop, no crop, no
    /// stretch), status bar + home indicator hidden,
    /// controls collected to the side edge (tap/swipe
    /// the handle to slide them in, swipe back /
    /// timeout to collect). Normal mode fits below the
    /// info-bar strip, centred in the remaining area.
    @State private var isFullscreen = false
    @State private var wakeSentFor: String?
    @State private var sideChromeHideTask: Task<Void, Never>?
    /// Left button currently held by a long-press drag.
    @State private var mouseDown = false
    @State private var cursorPos: (x: Double, y: Double) = (0.5, 0.5)
    @State private var lastMoveAt = Date.distantPast
    /// Sticky modifiers from the keyboard row: "shift"/"ctrl"/"alt".
    @State private var modifiers: Set<String> = []
    @State private var showKeyboard = false
    @FocusState private var keyboardFocused: Bool
    /// Set when no first frame arrives within 15s, so a stuck
    /// "connecting" screen says what to check instead of
    /// spinning silently.
    @State private var showSlowHint = false
    @State private var viewOnly = false
    @State private var showControlGuide = false
    /// Android keyboard direct-input: typed text is buffered
    /// briefly (IME commits arrive in bursts) then sent as
    /// one agent `text` command; sends are chained so text
    /// and keys can never overtake each other.
    @State private var androidTextBuffer = ""
    @State private var androidTextTask: Task<Void, Never>?
    @State private var androidSendChain: Task<Void, Never>?

    // Picture zoom (pinch / magnify button), local only.
    @State private var zoomScale: CGFloat = 1
    @State private var zoomOffset: CGSize = .zero
    @State private var pinchActive = false
    @State private var pinchStartScale: CGFloat = 1
    @State private var pinchAnchorNorm: (x: Double, y: Double) = (0.5, 0.5)
    @State private var twoFingerAccum: CGSize = .zero

    // Gesture bookkeeping.
    @State private var touchStart: CGPoint?
    @State private var touchStartAt = Date()
    @State private var panLast: CGPoint?
    @State private var longPressStart: CGPoint?
    @State private var longPressDragging = false

    // Orientation -> display resolution request.
    @State private var viewportSize: CGSize = .zero
    @State private var fittedRectState: CGRect = .zero
    @State private var lastDisplayKey: String?
    @State private var lastDisplayAspect: CGFloat?
    @State private var displayRequestTask: Task<Void, Never>?

    private var device: RemoteSession.Device? { session.connected }
    private var isAndroid: Bool { device?.kind == "android" }
    /// Kind while still connecting (no `connected` yet), for
    /// the waiting / slow-hint wording only.
    private var connectingIsAndroid: Bool {
        isAndroid || session.devices.first {
            $0.name == session.connectingName
        }?.kind == "android"
    }

    /// Viewer backdrop: near-black blue-gray in both
    /// appearances. The letterbox, the info-bar strip
    /// and the connecting state all sit on it, so the
    /// pale page background never frames the picture
    /// (and the white connecting text stays readable).
    private var remoteBackdrop: Color {
        Color(red: 0.04, green: 0.06, blue: 0.08)
    }

    var body: some View {
        ZStack {
            remoteBackdrop
                .ignoresSafeArea()
            // Picture hard left; the narrow icon rail on
            // the right is the Android control strip
            // instead of dead black bar. In fullscreen the
            // rail collects to the edge and the picture
            // fits the whole display.
            HStack(spacing: isFullscreen ? 0 : 6) {
                // Only the picture ignores the container
                // safe area: bottom edge in normal mode
                // (centred below the info-bar strip, the
                // letterbox split evenly), every edge in
                // fullscreen so the fit reaches the
                // physical display. Chrome / rail keep
                // the safe area, so no control sits under
                // the island or home indicator.
                // `.container` only, never `.keyboard`:
                // with the keyboard up the picture refits
                // above it instead of hiding behind it.
                screen
                    .ignoresSafeArea(
                        .container,
                        edges: isFullscreen ? .all : .bottom)
                if connectingIsAndroid, !isFullscreen {
                    // Rail top buttons start below the info
                    // bar strip; bottom keys stay put.
                    androidRail
                        .frame(width: 48)
                        .padding(.top, Self.topBarHeight)
                }
            }
            VStack(spacing: 0) {
                if !isFullscreen {
                    topInfoBar
                }
                Spacer(minLength: 0)
                if showKeyboard {
                    keyboardPanel
                }
            }
            .zIndex(2)
            if isFullscreen {
                fullscreenChrome.zIndex(3)
            } else if !connectingIsAndroid {
                sideChrome.zIndex(3)
            }
        }
        // The ZStack itself never ignores the safe area:
        // only `screen` does (above), so the top chrome,
        // side handle and slide-in rail/panel always lay
        // out inside it. Expanding the whole stack used
        // to push chrome under the island / home
        // indicator and, with the shell's `.clipped()`,
        // cut the picture at the safe-area bounds.
        .statusBarHidden(isFullscreen)
        .persistentSystemOverlays(
            isFullscreen ? .hidden : .automatic)
        .animation(YangMotion.spring, value: isFullscreen)
        .onChange(of: isFullscreen) { fullscreen in
            // The shell hides the status bar from this;
            // zoom resets so a stale offset can never
            // leave the picture off-centre in either fit.
            RemoteFullscreenState.shared.isFullscreen =
                fullscreen
            zoomScale = 1
            zoomOffset = .zero
            // The picture area changed height (info bar
            // strip in/out): re-check the Windows
            // resolution, but requestDisplay ignores
            // small aspect changes, so toggling
            // fullscreen does not churn the desktop size.
            requestDisplay(size: viewportSize)
        }
        .onDisappear {
            RemoteFullscreenState.shared.isFullscreen = false
            sideChromeHideTask?.cancel()
            displayRequestTask?.cancel()
            // Never leave the Windows button held down
            // because the viewer went away mid-drag.
            if mouseDown {
                session.mouse("mouse_up", x: cursorPos.x,
                              y: cursorPos.y)
                mouseDown = false
            }
            longPressDragging = false
        }
        .alert("观看模式", isPresented: $showControlGuide) { Button("知道了", role: .cancel) {} } message: { Text("当前没有控制权限，只能观看。在安卓端打开 YANG，开启无障碍后即可操作。") }
        .task {
            await checkControl()
            wakeAndroidIfNeeded()
        }
        .onChange(of: session.connected?.id) { _ in
            // Per-session state: typed-text diff, sticky
            // modifiers, zoom, cursor, and the display-size
            // request (a fresh connection needs it re-sent
            // even at the same orientation).
            modifiers = []
            wakeSentFor = nil
            wakeAndroidIfNeeded()
            zoomScale = 1
            zoomOffset = .zero
            cursorPos = (0.5, 0.5)
            lastDisplayKey = nil
            lastDisplayAspect = nil
            requestDisplay(size: viewportSize)
        }
        .task(id: slowHintKey) {
            showSlowHint = false
            guard session.frame == nil,
                  session.connectingName != nil
                      || session.connected != nil
            else { return }
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, session.frame == nil
            else { return }
            showSlowHint = true
        }
    }

    /// Restarts the slow-connect timer whenever the target
    /// changes or the first frame lands (frame present hides
    /// the hint again).
    private var slowHintKey: String {
        (session.connectingName ?? session.connected?.id ?? "-")
            + (session.frame == nil ? "|waiting" : "|live")
    }

    // MARK: - Top info bar / floating chrome

    /// Deep blue-gray ink #0a1d2b, fixed in both appearances:
    /// the capsules are near-white glass over the picture, so
    /// their icons must not flip with the app theme.
    private var remoteInk: Color {
        Color(red: 10 / 255, green: 29 / 255, blue: 43 / 255)
    }

    /// One surface for every floating control: white 92%
    /// liquid glass micro-tinted sky #6fc2f7 -> mint #5fe0b8,
    /// hairline highlight, light shadow. Nothing else over
    /// the picture gets its own white.
    private func remoteGlass<S: Shape>(_ shape: S) -> some View {
        shape
            .fill(Color.white.opacity(0.92))
            .overlay(shape.fill(LinearGradient(
                colors: [YangTheme.skyLight.opacity(0.20),
                         YangTheme.mint.opacity(0.16)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing)))
            .overlay(shape.stroke(
                Color.white.opacity(0.65), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.16),
                    radius: 8, y: 2)
    }

    /// Height of the dedicated strip under the status
    /// bar that holds the info bar. The fit picture
    /// never enters it (fittedRect reserves it), so the
    /// bar never overlaps the picture.
    private static let topBarHeight: CGFloat = 44

    /// The one top info bar: ● 在线/连接中 · 延迟 · 帧率
    /// · 通道 on the left, red X disconnect at the
    /// right, flat on the dark backdrop (no white slab,
    /// no shadow spilling onto the picture). Placeholders
    /// keep the width stable before the first ping/frame
    /// stats land. The strip itself is a solid hit area,
    /// so touches on it never fall through to the
    /// picture gesture.
    private var topInfoBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(session.frame == nil
                      ? Color.orange : Color.green)
                .frame(width: 8, height: 8)
            Text(session.frame == nil ? "连接中" : "在线")
                .font(.caption.weight(.semibold))
                .fixedSize()
            infoItem(session.latencyMs.map {
                "· \(Int($0.rounded()))ms"
            } ?? "· --ms")
            infoItem(session.fps.map { "· \($0)fps" }
                     ?? "· --fps")
            infoItem("· " + channelText)
            Spacer(minLength: 0)
            disconnectButton
        }
        .foregroundStyle(Color.white.opacity(0.92))
        .padding(.leading, 14)
        .padding(.trailing, 5)
        .frame(height: Self.topBarHeight)
        .background(remoteBackdrop
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 0.5)
            })
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityElement(children: .contain)
    }

    private func infoItem(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Color.white.opacity(0.62))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    /// Live control channel for the top bar: the session
    /// mode is the truth — 局域网直连 on this WiFi, P2P直连
    /// for a punched UDP path, 中继 otherwise. While a P2P
    /// attempt is still punching, mode is still .relay and
    /// the connecting hint says P2P直连中… instead.
    private var channelText: String {
        switch session.mode {
        case .lan: return "局域网直连"
        case .p2p: return "P2P直连"
        case .relay: return "中继"
        }
    }

    /// Red double-circle disconnect, top-right.
    private var disconnectButton: some View {
        Button {
            YangAPI.haptic()
            showKeyboard = false
            keyboardFocused = false
            isFullscreen = false
            session.disconnectViewer()
        } label: {
            ZStack {
                Circle().fill(Color.red.opacity(0.16))
                Circle().stroke(Color.red, lineWidth: 2)
                    .padding(3)
                Image(systemName: "xmark")
                    .font(.system(size: 12,
                                  weight: .bold))
                    .foregroundStyle(Color.red)
            }
            .frame(width: 38, height: 38)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("断开连接")
    }

    /// Fullscreen chrome: a slim right-edge handle; tap or
    /// swipe it left and the icon rail slides in, swipe
    /// it right (or wait) and it collects again. The rail
    /// is only as tall as its buttons, upper-middle
    /// on the side edge -- never a full-height bar.
    private var fullscreenChrome: some View {
        GeometryReader { geo in
            ZStack(alignment: .trailing) {
                if showSideChrome {
                    Group {
                        if connectingIsAndroid {
                            androidRail.frame(width: 48)
                        } else {
                            windowsRail
                        }
                    }
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity,
                           alignment: .topTrailing)
                    .padding(.trailing, 8)
                    .padding(.top, geo.size.height * 0.18)
                    .transition(.move(edge: .trailing)
                        .combined(with: .opacity))
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24)
                            .onEnded { value in
                                if value.translation.width > 32 {
                                    hideSideChrome()
                                }
                            })
                } else {
                    sideHandle
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity,
                               alignment: .topTrailing)
                        .padding(.top, geo.size.height * 0.18)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width,
                   height: geo.size.height)
        }
    }

    /// Connecting to Android auto-wakes it: a fully
    /// screen-off phone never answers the share request,
    /// but the agent channel still takes the wake key.
    /// Once per session, retried once if no frame lands.
    private func wakeAndroidIfNeeded() {
        guard connectingIsAndroid else { return }
        let key = session.connected?.id
            ?? session.connectingName ?? "android"
        guard wakeSentFor != key else { return }
        wakeSentFor = key
        Task {
            for attempt in 0..<2 {
                do {
                    _ = try await AgentControl.send(
                        ["type": "key", "key": "wake"],
                        wait: 8)
                    YangAPI.diag("remote_android_wake_sent",
                                 "attempt=\(attempt)")
                    return
                } catch {
                    YangAPI.diag(
                        "remote_android_wake_failed",
                        YangAPI.friendly(error))
                    if session.frame != nil { return }
                    try? await Task.sleep(
                        nanoseconds: 3_000_000_000)
                    if session.frame != nil { return }
                }
            }
        }
    }

    private func focusKeyboardSoon() {
        keyboardFocused = false
        guard showKeyboard else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            if showKeyboard { keyboardFocused = true }
        }
    }

    private func toggleZoom() {
        withAnimation(YangMotion.spring) {
            if zoomScale > 1.01 {
                zoomScale = 1
                zoomOffset = .zero
            } else {
                // 2x centred on the pointer (screen centre
                // for Android, which has no pointer).
                zoomScale = 2
                let focus = isAndroid
                    ? (x: 0.5, y: 0.5) : cursorPos
                zoomOffset = clampedOffset(
                    CGSize(
                        width: (0.5 - focus.x)
                            * fittedRectState.width * 2,
                        height: (0.5 - focus.y)
                            * fittedRectState.height * 2),
                    scale: 2, fitted: fittedRectState)
            }
        }
    }

    /// Zoom pan limits against the picture *area*, not
    /// the fitted rect: a zoomed letterboxed picture may
    /// grow into the letterbox and fill the screen, but
    /// never pans so far that a blank edge enters the
    /// area on an axis the zoomed picture covers. On an
    /// axis it does not cover yet, it stays centred.
    private func clampedOffset(
        _ offset: CGSize, scale: CGFloat, fitted: CGRect
    ) -> CGSize {
        let area = viewportSize == .zero
            ? fitted : pictureArea(in: viewportSize)
        let maxX = max(
            0, (scale * fitted.width - area.width) / 2)
        let maxY = max(
            0, (scale * fitted.height - area.height) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, offset.width)),
            height: min(maxY, max(-maxY, offset.height)))
    }

    private func checkControl() async {
        guard isAndroid || connectingIsAndroid else { return }
        if let o = try? await YangAPI.json("/api/agent/status?limit=1", authorized: true) {
            viewOnly = (o["ws_connected"] as? Bool ?? o["wsConnected"] as? Bool) != true
        }
    }
    // MARK: - Keyboard panel

    /// Slim modifier row only -- no input board. The text
    /// field is invisible; committed characters go straight
    /// to the computer as they are typed and are cleared
    /// immediately, so nothing accumulates on the phone.
    private var keyboardPanel: some View {
        VStack(spacing: 0) {
            if isAndroid {
                // Android direct input: no modifier row, just
                // delete / enter / close above the system
                // keyboard; committed text goes straight to
                // the phone as agent `text` commands.
                HStack(spacing: 5) {
                    modifierKey("⌫") { sendAndroidKey("delete") }
                    modifierKey("回车") { sendAndroidKey("enter") }
                    modifierKey("收起") {
                        showKeyboard = false
                        keyboardFocused = false
                    }
                }
                .padding(4)
                .background(remoteGlass(
                    Capsule(style: .continuous)))
                RemoteKeyboardField(
                    isFocused: keyboardFocused,
                    onText: { queueAndroidText($0) },
                    onBackspace: { sendAndroidKey("delete") },
                    onSubmit: { sendAndroidKey("enter") })
                    .frame(height: 1)
                    .opacity(0.01)
            } else {
                HStack(spacing: 5) {
                    modifierKey("esc") { sendKey("Escape") }
                    stickyKey("shift")
                    stickyKey("ctrl")
                    stickyKey("alt")
                    modifierKey("del") { sendKey("Delete") }
                    modifierKey("tab") { sendKey("Tab") }
                    modifierKey("⌫") { sendKey("Backspace") }
                    modifierKey("键盘") { focusKeyboardSoon() }
                }
                .padding(4)
                .background(remoteGlass(
                    Capsule(style: .continuous)))
                RemoteKeyboardField(
                    isFocused: keyboardFocused,
                    onText: { text in
                        for character in text {
                            if modifiers.isEmpty {
                                session.key(String(character))
                            } else {
                                sendKey(String(character)
                                    .lowercased())
                            }
                        }
                    },
                    onBackspace: { sendKey("Backspace") },
                    onSubmit: { sendKey("Enter") })
                    .frame(height: 1)
                    .opacity(0.01)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private func queueAndroidText(_ text: String) {
        guard !viewOnly else { return }
        androidTextBuffer += text
        androidTextTask?.cancel()
        androidTextTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            flushAndroidText()
        }
    }

    private func flushAndroidText() {
        androidTextTask?.cancel()
        androidTextTask = nil
        let text = androidTextBuffer
        androidTextBuffer = ""
        guard !text.isEmpty else { return }
        enqueueAndroid {
            _ = try await AgentControl.send(
                ["type": "text", "text": text], wait: 12)
        }
    }

    private func sendAndroidKey(_ key: String) {
        guard !viewOnly else { return }
        // Buffered text first, then the key — order matters
        // for delete/enter right after typing.
        flushAndroidText()
        enqueueAndroid {
            _ = try await AgentControl.send(
                ["type": "key", "key": key], wait: 12)
        }
    }

    private func enqueueAndroid(
        _ operation: @escaping () async throws -> Void) {
        let previous = androidSendChain
        androidSendChain = Task { @MainActor in
            await previous?.value
            do {
                try await operation()
            } catch {
                toast.show("安卓输入失败："
                           + YangAPI.friendly(error))
                YangAPI.diag("remote_android_text_failed",
                             YangAPI.friendly(error))
            }
        }
    }

    private func modifierKey(
        _ title: String, action: @escaping () -> Void
    ) -> some View {
        Button(title) {
            YangAPI.haptic()
            action()
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(remoteInk)
        .frame(maxWidth: .infinity, minHeight: 32)
        .contentShape(RoundedRectangle(cornerRadius: 8,
                                       style: .continuous))
        .background(remoteInk.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 8,
                                         style: .continuous))
        .buttonStyle(.plain)
    }

    private func stickyKey(_ name: String) -> some View {
        let active = modifiers.contains(name)
        return Button(name) {
            YangAPI.haptic()
            if active { modifiers.remove(name) }
            else { modifiers.insert(name) }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(active ? Color.white : remoteInk)
        .frame(maxWidth: .infinity, minHeight: 32)
        .contentShape(RoundedRectangle(cornerRadius: 8,
                                       style: .continuous))
        .background(active ? remoteInk
                           : remoteInk.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 8,
                                         style: .continuous))
        .buttonStyle(.plain)
        .accessibilityLabel(name + (active ? " 已按下" : ""))
    }

    /// One key, honouring sticky modifiers: plain `key`, or
    /// `combo` "ctrl+alt+<key>" (existing combo naming:
    /// ctrl+c, alt+Tab, win+d). Win alone is combo "win".
    private func sendKey(_ key: String) {
        if key == "Win", modifiers.isEmpty {
            session.combo("win")
            return
        }
        if modifiers.isEmpty {
            session.key(key)
        } else {
            let order = ["ctrl", "alt", "shift"]
            let mods = order.filter { modifiers.contains($0) }
            session.combo((mods + [key]).joined(separator: "+"))
            modifiers = []
        }
    }

    // MARK: - Android right rail

    /// Narrow icon-only rail (48pt, no text): keyboard /
    /// fullscreen at the top, recents / home / back
    /// gathered at the bottom (back lowest,
    /// thumb-nearest). Disconnect lives in the top row
    /// (red double circle), repeated here in fullscreen
    /// where the top row is hidden.
    private var androidRail: some View {
        VStack(spacing: 8) {
            if isFullscreen {
                disconnectButton
                railButton("arrow.down.right.and.arrow.up.left",
                           "退出全屏") {
                    withAnimation(YangMotion.spring) {
                        isFullscreen = false
                    }
                    hideSideChrome()
                }
            }
            if viewOnly {
                railButton("wrench.and.screwdriver", "配对") {
                    showControlGuide = true
                }
            } else {
                railButton(showKeyboard
                           ? "keyboard.chevron.compact.down"
                           : "keyboard", "键盘") {
                    showKeyboard.toggle()
                    focusKeyboardSoon()
                    scheduleSideChromeHide()
                }
            }
            if !isFullscreen {
                railButton(
                    "arrow.up.left.and.arrow.down.right",
                    "全屏") {
                    withAnimation(YangMotion.spring) {
                        isFullscreen = true
                    }
                    showSideChrome = false
                }
            }
            // Fullscreen capsule is only as tall as its
            // buttons (blueprint); the spacer that pushes
            // nav keys to the thumb belongs to the
            // non-fullscreen side strip only.
            if !isFullscreen {
                Spacer(minLength: 0)
            }
            if !viewOnly {
                railButton("square", "最近") {
                    session.global("recents")
                    scheduleSideChromeHide()
                }
                railButton("house", "主页") {
                    session.global("home")
                    scheduleSideChromeHide()
                }
                railButton("chevron.left", "返回") {
                    session.global("back")
                    scheduleSideChromeHide()
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func railButton(_ symbol: String, _ title: String,
                            tint: Color? = nil,
                            action: @escaping () -> Void)
        -> some View {
        Button {
            YangAPI.haptic()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint == nil ? remoteInk
                                             : Color.red)
                .frame(width: 44, height: 44)
                .background(remoteGlass(Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: - Fullscreen side chrome

    /// Nothing over the picture but the icon rail and a
    /// slim edge handle; tapping it or swiping it left
    /// slides the rail out from the side. Rail and handle
    /// sit upper-middle on the side edge (blueprint), the rail
    /// only as tall as its buttons. The handle's *touch*
    /// area is far larger than the visible pill (40x120)
    /// so taps land on it, not the picture gesture.
    private var sideChrome: some View {
        GeometryReader { geo in
            ZStack(alignment: .trailing) {
                if showSideChrome {
                    windowsRail
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity,
                               alignment: .topTrailing)
                        .padding(.trailing, 8)
                        .padding(.top, geo.size.height * 0.18)
                        .transition(.move(edge: .trailing)
                            .combined(with: .opacity))
                } else {
                    sideHandle
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity,
                               alignment: .topTrailing)
                        .padding(.top, geo.size.height * 0.18)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var sideHandle: some View {
        Button {
            revealSideChrome()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(remoteInk.opacity(0.75))
                .frame(width: 18, height: 56)
                .background(remoteGlass(
                    Capsule(style: .continuous)))
                .frame(width: 40, height: 120,
                       alignment: .trailing)
                .padding(.trailing, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("显示操作")
        // Swipe-left insurance alongside the tap. Simultaneous,
        // so it can never swallow the button's own tap.
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if value.translation.width < -16 {
                        revealSideChrome()
                    }
                })
    }

    /// Windows icon rail, same shape as the Android rail:
    /// pure-icon glass circles, no text, no device name /
    /// stats (the top bar already carries those, and in
    /// fullscreen they are not worth covering the desktop
    /// for). Fullscreen toggle first, then zoom, keyboard,
    /// Windows key; disconnect only in fullscreen, where
    /// the top bar's X is gone. Swipe right collects it.
    private var windowsRail: some View {
        VStack(spacing: 10) {
            railButton(isFullscreen
                       ? "arrow.down.right.and.arrow.up.left"
                       : "arrow.up.left.and.arrow.down.right",
                       isFullscreen ? "退出全屏" : "全屏") {
                withAnimation(YangMotion.spring) {
                    isFullscreen.toggle()
                }
                hideSideChrome()
            }
            railButton(zoomScale > 1.01
                       ? "magnifyingglass.circle.fill"
                       : "magnifyingglass",
                       zoomScale > 1.01 ? "还原画面" : "放大画面") {
                toggleZoom()
                scheduleSideChromeHide()
            }
            railButton(showKeyboard
                       ? "keyboard.chevron.compact.down"
                       : "keyboard",
                       showKeyboard ? "收起键盘" : "键盘") {
                withAnimation(YangMotion.spring) {
                    showKeyboard.toggle()
                }
                focusKeyboardSoon()
                hideSideChrome()
            }
            windowsKeyButton
            if isFullscreen {
                railButton("xmark", "断开", tint: .red) {
                    sideChromeHideTask?.cancel()
                    showSideChrome = false
                    showKeyboard = false
                    keyboardFocused = false
                    isFullscreen = false
                    session.disconnectViewer()
                }
                .padding(.top, 6)
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.translation.width > 32,
                       abs(value.translation.height)
                           < abs(value.translation.width) {
                        hideSideChrome()
                    }
                })
    }

    /// Windows key, same glass circle as the other rail
    /// buttons but with the drawn 2x2 grid glyph (not the
    /// word "Win", not an SF symbol).
    private var windowsKeyButton: some View {
        Button {
            YangAPI.haptic()
            sendKey("Win")
            scheduleSideChromeHide()
        } label: {
            WindowsGridIcon()
                .fill(remoteInk)
                .frame(width: 17, height: 17)
                .frame(width: 44, height: 44)
                .background(remoteGlass(Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(device == nil)
        .opacity(device == nil ? 0.4 : 1)
        .accessibilityLabel("Windows 键")
    }

    private func revealSideChrome() {
        guard !showSideChrome else {
            scheduleSideChromeHide()
            return
        }
        YangAPI.haptic()
        withAnimation(YangMotion.spring) {
            showSideChrome = true
        }
        scheduleSideChromeHide()
    }

    /// 5 seconds untouched and the capsule slides away again;
    /// pressing a key or touching the panel restarts it.
    private func scheduleSideChromeHide() {
        sideChromeHideTask?.cancel()
        sideChromeHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            hideSideChrome()
        }
    }

    private func hideSideChrome() {
        sideChromeHideTask?.cancel()
        withAnimation(YangMotion.spring) {
            showSideChrome = false
        }
    }

    // MARK: - Picture + gestures

    private var screen: some View {
        GeometryReader { geo in
            let rect = fittedRect(in: geo.size)
            let display = displayRect(fitted: rect)
            ZStack {
                // Letterbox is the viewer's dark backdrop
                // (painted by the body), split evenly
                // around the centred fit picture.
                Color.clear
                if let frame = session.frame {
                    Image(uiImage: frame)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: display.width,
                               height: display.height)
                        .position(x: display.midX, y: display.midY)
                }
                if !isAndroid, session.frame != nil {
                    // Hand-drawn cursor, not the SF symbol: the
                    // symbol was centred on cursorPos, so its
                    // tip sat up-left of the click point and
                    // clicks landed at the cursor's body/bottom
                    // (2026-12-18). Here the tip is at (1, 1)
                    // in a 16x22 frame, so offsetting the frame
                    // centre by (+7, +10) puts the tip exactly
                    // on cursorPos -- what you point at is what
                    // gets clicked.
                    ZStack {
                        RemoteCursorIcon().fill(.white)
                        RemoteCursorIcon()
                            .stroke(.black, lineWidth: 1.2)
                    }
                    .frame(width: 16, height: 22)
                    .shadow(color: .black.opacity(0.8), radius: 2)
                    .position(
                        x: display.minX
                            + cursorPos.x * display.width + 7,
                        y: display.minY
                            + cursorPos.y * display.height + 10)
                    .allowsHitTesting(false)
                }
                if session.frame == nil {
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text(session.connectingHint
                             ?? (connectingIsAndroid
                                 ? "连接中…"
                                 : "正在连接画面…"))
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                        if showSlowHint {
                            Text(connectingIsAndroid
                                 ? "请在安卓上确认共享"
                                 : "连接较慢，请检查网络")
                                .font(.caption)
                                .foregroundStyle(
                                    .white.opacity(0.6))
                        }
                    }
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
                }
                RemoteGestureView(callbacks: gestureCallbacks(
                    fitted: rect, display: display))
            }
            // Square clip to the viewport only (zoom
            // overflow): a rounded clip cut the
            // picture's corners, worst in fullscreen
            // where it reaches the physical corners.
            .clipped()
            .onAppear {
                viewportSize = geo.size
                fittedRectState = rect
                requestDisplay(size: geo.size)
            }
            .onChange(of: geo.size) { size in
                viewportSize = size
                // Rotation (or split-view resize): ask the
                // controlled end for a matching resolution.
                requestDisplay(size: size)
            }
            .onChange(of: rect) { fittedRectState = $0 }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Area the picture may occupy inside the screen
    /// geometry: the whole size in fullscreen (physical
    /// display, safe area ignored), else the area below
    /// the info-bar strip, so the bar never overlaps the
    /// picture. Shared by fittedRect and requestDisplay
    /// so the requested Windows resolution matches the
    /// area the picture actually gets.
    private func pictureArea(in size: CGSize) -> CGRect {
        if isFullscreen {
            return CGRect(origin: .zero, size: size)
        }
        return CGRect(
            x: 0, y: Self.topBarHeight,
            width: size.width,
            height: max(1, size.height - Self.topBarHeight))
    }

    /// Aspect-FIT in both modes: whole picture, correct
    /// ratio, never stretched, never cropped, centred in
    /// the picture area and touching it on at least one
    /// axis. (The old fullscreen aspect-FILL cropped the
    /// desktop's edges -- taskbar included -- and the old
    /// normal mode anchored the picture to the bottom
    /// under one huge top blank.)
    private func fittedRect(in size: CGSize) -> CGRect {
        let imageSize = session.frame?.size
            ?? CGSize(width: device?.screenW ?? 1280,
                      height: device?.screenH ?? 720)
        guard imageSize.width > 0, imageSize.height > 0,
              size.width > 0, size.height > 0 else {
            return CGRect(origin: .zero, size: size)
        }
        let area = pictureArea(in: size)
        let scale = min(area.width / imageSize.width,
                        area.height / imageSize.height)
        let fitted = CGSize(width: imageSize.width * scale,
                            height: imageSize.height * scale)
        return CGRect(
            x: area.minX + (area.width - fitted.width) / 2,
            y: area.minY + (area.height - fitted.height) / 2,
            width: fitted.width, height: fitted.height)
    }

    private func displayRect(fitted: CGRect) -> CGRect {
        let size = CGSize(width: fitted.width * zoomScale,
                          height: fitted.height * zoomScale)
        return CGRect(
            x: fitted.midX + zoomOffset.width - size.width / 2,
            y: fitted.midY + zoomOffset.height - size.height / 2,
            width: size.width, height: size.height)
    }

    private func normalized(_ point: CGPoint,
                            in rect: CGRect) -> (x: Double, y: Double) {
        (x: min(1, max(0, Double((point.x - rect.minX) / rect.width))),
         y: min(1, max(0, Double((point.y - rect.minY) / rect.height))))
    }

    /// Ask a connected Windows machine to match the
    /// picture area's aspect, so the desktop itself
    /// adapts to portrait / landscape instead of a 16:9
    /// frame letterboxing on a tall phone: long edge
    /// 1024, ratio clamped to phone-like 0.45...2.2
    /// (the old 3:4...4:3 clamp still left big letterbox
    /// bars in both orientations). If the controlled end
    /// refuses the mode, aspect-fit still shows the whole
    /// frame. Debounced (rotation reports intermediate
    /// sizes), deduped per device + size, small aspect
    /// changes ignored (fullscreen toggle must not churn
    /// the desktop size), never sent while the keyboard
    /// is up (its height would fake a squat aspect and
    /// flip the resolution mid-typing; closing it
    /// re-reports the true size). Re-sent on reconnect
    /// via the lastDisplayKey reset. Android's screen is
    /// its own: never sent.
    private func requestDisplay(size: CGSize) {
        guard let device, device.kind != "android",
              !showKeyboard,
              size.width > 0, size.height > 0 else { return }
        let area = pictureArea(in: size)
        let aspect = min(max(area.width / area.height,
                             0.45), 2.2)
        // 15% band: entering/leaving fullscreen changes
        // the area aspect by ~12-14% in portrait, and
        // that must not churn the desktop size; a real
        // rotation changes it several-fold.
        if let last = lastDisplayAspect,
           abs(aspect - last) / last < 0.15 {
            return
        }
        let portrait = aspect < 1
        let width: Int
        let height: Int
        if portrait {
            height = 1024
            width = Int((1024 * aspect / 2).rounded()) * 2
        } else {
            width = 1024
            height = Int((1024 / aspect / 2).rounded()) * 2
        }
        let key = "\(device.id)-\(width)x\(height)"
        guard key != lastDisplayKey else { return }
        displayRequestTask?.cancel()
        displayRequestTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            lastDisplayKey = key
            lastDisplayAspect = aspect
            session.requestDisplaySize(
                width: width, height: height,
                orientation: portrait
                    ? "portrait" : "landscape")
            YangAPI.diag("remote_display_request",
                         "\(width)x\(height)")
        }
    }

    private func gestureCallbacks(
        fitted: CGRect, display: CGRect
    ) -> RemoteGestureCallbacks {
        RemoteGestureCallbacks(
            onPanBegan: { point in
                touchStart = point
                touchStartAt = Date()
                panLast = point
            },
            onPanChanged: { point in
                guard let last = panLast else {
                    panLast = point
                    return
                }
                panLast = point
                guard device != nil, !isAndroid else { return }
                // Relative trackpad: finger delta moves the
                // pointer (1.4x), wherever the finger is.
                moveCursor(
                    dx: point.x - last.x, dy: point.y - last.y,
                    display: display, fitted: fitted)
            },
            onPanEnded: { point in
                panLast = nil
                guard device != nil, isAndroid, !viewOnly,
                      let start = touchStart else { return }
                touchStart = nil
                let from = normalized(start, in: display)
                let to = normalized(point, in: display)
                guard hypot(to.x - from.x, to.y - from.y) >= 0.02
                else { return }
                let heldMs = Int(Date().timeIntervalSince(
                    touchStartAt) * 1000)
                session.swipe(
                    x1: from.x, y1: from.y, x2: to.x, y2: to.y,
                    durationMs: min(max(heldMs, 80), 2000))
            },
            onPanCancelled: {
                panLast = nil
                touchStart = nil
            },
            onTap: { point in
                guard device != nil else { return }
                if isAndroid {
                    guard !viewOnly else { return }
                    let pos = normalized(point, in: display)
                    session.tap(x: pos.x, y: pos.y)
                } else {
                    session.mouse("tap", x: cursorPos.x,
                                  y: cursorPos.y)
                }
            },
            onLongPressBegan: { point in
                longPressStart = point
                longPressDragging = false
            },
            onLongPressChanged: { point in
                guard device != nil, !isAndroid,
                      !longPressDragging,
                      let start = longPressStart,
                      hypot(point.x - start.x,
                            point.y - start.y) > 12
                else { return }
                // Long press then move = drag: hold the left
                // button while the pan moves the pointer.
                longPressDragging = true
                mouseDown = true
                session.mouse("mouse_down", x: cursorPos.x,
                              y: cursorPos.y)
            },
            onLongPressEnded: { point in
                defer {
                    longPressStart = nil
                    longPressDragging = false
                }
                guard device != nil else { return }
                if isAndroid {
                    guard !viewOnly else { return }
                    let pos = normalized(point, in: display)
                    session.swipe(
                        x1: pos.x, y1: pos.y, x2: pos.x, y2: pos.y,
                        durationMs: 600)
                } else if longPressDragging {
                    session.mouse("mouse_up", x: cursorPos.x,
                                  y: cursorPos.y)
                    mouseDown = false
                } else {
                    // Stationary long press = right click.
                    session.mouse("tap", x: cursorPos.x,
                                  y: cursorPos.y, button: 2)
                }
            },
            onLongPressCancelled: {
                if longPressDragging {
                    session.mouse("mouse_up", x: cursorPos.x,
                                  y: cursorPos.y)
                    mouseDown = false
                }
                longPressStart = nil
                longPressDragging = false
            },
            onTwoFingerPan: { delta in
                guard device != nil, !pinchActive else { return }
                twoFingerAccum.width += delta.width
                twoFingerAccum.height += delta.height
                // One wheel notch per 28pt of travel; fingers
                // up scrolls down, like a trackpad.
                while twoFingerAccum.height <= -28 {
                    twoFingerAccum.height += 28
                    scroll(delta: -120, deltaX: 0)
                }
                while twoFingerAccum.height >= 28 {
                    twoFingerAccum.height -= 28
                    scroll(delta: 120, deltaX: 0)
                }
                while twoFingerAccum.width <= -28 {
                    twoFingerAccum.width += 28
                    scroll(delta: 0, deltaX: -120)
                }
                while twoFingerAccum.width >= 28 {
                    twoFingerAccum.width -= 28
                    scroll(delta: 0, deltaX: 120)
                }
            },
            onPinchBegan: { point in
                pinchActive = true
                pinchStartScale = zoomScale
                pinchAnchorNorm = normalized(point, in: display)
                twoFingerAccum = .zero
            },
            onPinchChanged: { scale, point in
                let newScale = min(4, max(1, pinchStartScale * scale))
                zoomScale = newScale
                // Keep the pinched picture point under the
                // fingers as the picture grows/shrinks.
                let size = CGSize(
                    width: fitted.width * newScale,
                    height: fitted.height * newScale)
                let minX = point.x - pinchAnchorNorm.x * size.width
                let minY = point.y - pinchAnchorNorm.y * size.height
                zoomOffset = clampedOffset(
                    CGSize(
                        width: minX + size.width / 2 - fitted.midX,
                        height: minY + size.height / 2 - fitted.midY),
                    scale: newScale, fitted: fitted)
            },
            onPinchEnded: {
                pinchActive = false
                twoFingerAccum = .zero
                if zoomScale < 1.05 {
                    withAnimation(YangMotion.spring) {
                        zoomScale = 1
                        zoomOffset = .zero
                    }
                }
            })
    }

    private func scroll(delta: Int, deltaX: Int) {
        if isAndroid {
            // No wheel on Android: a short centre swipe.
            if delta != 0 {
                session.swipe(
                    x1: 0.5, y1: delta < 0 ? 0.65 : 0.35,
                    x2: 0.5, y2: delta < 0 ? 0.35 : 0.65,
                    durationMs: 200)
            }
        } else {
            session.wheel(delta: delta, deltaX: deltaX,
                          x: cursorPos.x, y: cursorPos.y)
        }
    }

    private func moveCursor(dx: CGFloat, dy: CGFloat,
                            display: CGRect, fitted: CGRect) {
        // Divide by the displayed (zoomed) picture size, not
        // the fitted size, so the tip tracks the finger at
        // the same rate at every zoom level.
        guard display.width > 0, display.height > 0 else { return }
        cursorPos = (
            x: min(1, max(0, cursorPos.x
                + Double(dx / display.width) * 1.4)),
            y: min(1, max(0, cursorPos.y
                + Double(dy / display.height) * 1.4)))
        if Date().timeIntervalSince(lastMoveAt) > 0.016 {
            lastMoveAt = Date()
            session.mouse("mouse_move", x: cursorPos.x,
                          y: cursorPos.y)
        }
        followCursor(fitted: fitted)
    }

    /// Zoomed in, pan the picture just enough to keep the
    /// pointer inside the viewport (single finger is the
    /// pointer, two fingers scroll -- neither pans).
    private func followCursor(fitted: CGRect) {
        guard zoomScale > 1.01 else { return }
        let display = displayRect(fitted: fitted)
        let point = CGPoint(
            x: display.minX + cursorPos.x * display.width,
            y: display.minY + cursorPos.y * display.height)
        // Keep the pointer inside the picture area
        // (below the info bar, or the whole display in
        // fullscreen): the zoomed picture may extend
        // into the letterbox, so the fitted rect's own
        // edges are not the visible bounds.
        let visible = viewportSize == .zero
            ? fitted : pictureArea(in: viewportSize)
        guard !visible.isNull, !visible.isEmpty else { return }
        var shift = CGSize.zero
        let inset: CGFloat = 48
        if point.x < visible.minX + inset {
            shift.width = visible.minX + inset - point.x
        } else if point.x > visible.maxX - inset {
            shift.width = visible.maxX - inset - point.x
        }
        if point.y < visible.minY + inset {
            shift.height = visible.minY + inset - point.y
        } else if point.y > visible.maxY - inset {
            shift.height = visible.maxY - inset - point.y
        }
        guard shift != .zero else { return }
        zoomOffset = clampedOffset(
            CGSize(width: zoomOffset.width + shift.width,
                   height: zoomOffset.height + shift.height),
            scale: zoomScale, fitted: fitted)
    }
}

/// Windows key glyph: 2x2 rounded squares, drawn (not the
/// word "Win", not an SF symbol) so it reads as the Windows
/// key in the side panel.
private struct WindowsGridIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let gap = rect.width * 0.12
        let cell = (rect.width - gap) / 2
        let radius = cell * 0.28
        for row in 0..<2 {
            for column in 0..<2 {
                let origin = CGPoint(
                    x: rect.minX + CGFloat(column) * (cell + gap),
                    y: rect.minY + CGFloat(row) * (cell + gap))
                path.addRoundedRect(
                    in: CGRect(origin: origin,
                               size: CGSize(width: cell,
                                            height: cell)),
                    cornerSize: CGSize(width: radius,
                                       height: radius))
            }
        }
        return path
    }
}

/// Remote pointer arrow with known geometry: tip at (1, 1)
/// inside a 16x22 frame, tail bottom-right, like the real
/// Windows cursor. Drawn (not an SF symbol) so the tip can
/// be aligned exactly on the click coordinate.
private struct RemoteCursorIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 1,
                              y: rect.minY + 1))
        path.addLine(to: CGPoint(x: rect.minX + 1,
                                 y: rect.minY + 17.5))
        path.addLine(to: CGPoint(x: rect.minX + 5.2,
                                 y: rect.minY + 13.6))
        path.addLine(to: CGPoint(x: rect.minX + 7.8,
                                 y: rect.minY + 20.5))
        path.addLine(to: CGPoint(x: rect.minX + 10.6,
                                 y: rect.minY + 19.3))
        path.addLine(to: CGPoint(x: rect.minX + 8.1,
                                 y: rect.minY + 12.6))
        path.addLine(to: CGPoint(x: rect.minX + 14.5,
                                 y: rect.minY + 12.6))
        path.closeSubpath()
        return path
    }
}

// MARK: - Gesture surface

/// UIKit recognizers for what SwiftUI gestures can't express:
/// one-finger pan (pointer), tap, long press (right click /
/// drag), two-finger pan (scroll) and pinch (zoom picture).
/// Transparent and below the chrome, so capsule / panel /
/// handle touches never reach it.
private struct RemoteGestureCallbacks {
    var onPanBegan: (CGPoint) -> Void
    var onPanChanged: (CGPoint) -> Void
    var onPanEnded: (CGPoint) -> Void
    var onPanCancelled: () -> Void
    var onTap: (CGPoint) -> Void
    var onLongPressBegan: (CGPoint) -> Void
    var onLongPressChanged: (CGPoint) -> Void
    var onLongPressEnded: (CGPoint) -> Void
    var onLongPressCancelled: () -> Void
    var onTwoFingerPan: (CGSize) -> Void
    var onPinchBegan: (CGPoint) -> Void
    var onPinchChanged: (CGFloat, CGPoint) -> Void
    var onPinchEnded: () -> Void
}

private struct RemoteGestureView: UIViewRepresentable {
    var callbacks: RemoteGestureCallbacks

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let coordinator = context.coordinator
        coordinator.callbacks = callbacks

        let pan = UIPanGestureRecognizer(
            target: coordinator, action: #selector(Coordinator.pan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.delegate = coordinator
        view.addGestureRecognizer(pan)

        let twoFinger = UIPanGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.twoFingerPan(_:)))
        twoFinger.minimumNumberOfTouches = 2
        twoFinger.maximumNumberOfTouches = 2
        twoFinger.delegate = coordinator
        view.addGestureRecognizer(twoFinger)

        let pinch = UIPinchGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.pinch(_:)))
        pinch.delegate = coordinator
        view.addGestureRecognizer(pinch)

        let longPress = UILongPressGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.longPress(_:)))
        longPress.minimumPressDuration = 0.45
        // Mostly still to start (a slow pointer swipe must not
        // become a drag); once recognized, movement is free.
        longPress.allowableMovement = 14
        longPress.delegate = coordinator
        view.addGestureRecognizer(longPress)

        let tap = UITapGestureRecognizer(
            target: coordinator, action: #selector(Coordinator.tap(_:)))
        tap.delegate = coordinator
        // A tap is only a tap if it didn't turn into a long
        // press or a pointer swipe.
        tap.require(toFail: longPress)
        tap.require(toFail: pan)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.callbacks = callbacks
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var callbacks: RemoteGestureCallbacks?

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            // Pointer pan + long press (drag), and two-finger
            // scroll + pinch (pinch suppresses scroll while
            // active). Everything else stays exclusive.
            let panWithLongPress =
                (gestureRecognizer is UIPanGestureRecognizer
                    && other is UILongPressGestureRecognizer)
                || (gestureRecognizer is UILongPressGestureRecognizer
                    && other is UIPanGestureRecognizer)
            let panWithPinch =
                (gestureRecognizer is UIPanGestureRecognizer
                    && other is UIPinchGestureRecognizer)
                || (gestureRecognizer is UIPinchGestureRecognizer
                    && other is UIPanGestureRecognizer)
            return panWithLongPress || panWithPinch
        }

        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let point = recognizer.location(in: view)
            switch recognizer.state {
            case .began: callbacks?.onPanBegan(point)
            case .changed: callbacks?.onPanChanged(point)
            case .ended: callbacks?.onPanEnded(point)
            case .cancelled, .failed: callbacks?.onPanCancelled()
            default: break
            }
        }

        @objc func twoFingerPan(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view,
                  recognizer.state == .changed else { return }
            let translation = recognizer.translation(in: view)
            recognizer.setTranslation(.zero, in: view)
            callbacks?.onTwoFingerPan(
                CGSize(width: translation.x, height: translation.y))
        }

        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let point = recognizer.location(in: view)
            switch recognizer.state {
            case .began: callbacks?.onPinchBegan(point)
            case .changed:
                callbacks?.onPinchChanged(recognizer.scale, point)
            case .ended, .cancelled, .failed:
                callbacks?.onPinchEnded()
            default: break
            }
        }

        @objc func longPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let point = recognizer.location(in: view)
            switch recognizer.state {
            case .began: callbacks?.onLongPressBegan(point)
            case .changed: callbacks?.onLongPressChanged(point)
            case .ended: callbacks?.onLongPressEnded(point)
            case .cancelled, .failed:
                callbacks?.onLongPressCancelled()
            default: break
            }
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view,
                  recognizer.state == .ended else { return }
            callbacks?.onTap(recognizer.location(in: view))
        }
    }
}

/// Invisible keyboard field: committed text is reported
/// immediately and cleared, so typing goes straight to the
/// computer with no board to read or send from. Chinese IME
/// composition (marked text) is held until a character is
/// chosen. Backspace on the empty field still reaches the
/// computer via the delegate.
private struct RemoteKeyboardField: UIViewRepresentable {
    var isFocused: Bool
    var onText: (String) -> Void
    var onBackspace: () -> Void
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.returnKeyType = .default
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.textColor = .clear
        field.tintColor = .clear
        field.addTarget(context.coordinator,
                        action: #selector(Coordinator.changed(_:)),
                        for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if isFocused, !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        } else if !isFocused, field.isFirstResponder {
            field.resignFirstResponder()
        }
        context.coordinator.wasFocused = isFocused
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: RemoteKeyboardField
        var wasFocused = false

        init(_ parent: RemoteKeyboardField) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            guard field.markedTextRange == nil,
                  let text = field.text, !text.isEmpty
            else { return }
            field.text = ""
            parent.onText(text)
        }

        func textField(
            _ field: UITextField,
            shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            // Backspace with nothing composed: forward it.
            if string.isEmpty, field.markedTextRange == nil,
               (field.text ?? "").isEmpty {
                parent.onBackspace()
                return false
            }
            return true
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.onSubmit()
            return false
        }
    }
}

// MARK: - Share link sheet

private struct ShareLinkSheet: View {
    var device: RemoteSession.Device
    var toast: ToastCenter
    var existing: [RemoteView.RemoteShare] = []
    var onRevoke: (RemoteView.RemoteShare) -> Void = { _ in }
    var onCreated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var minutesChoice = 60
    @State private var customMinutes = "30"
    @State private var password = ShareLinkSheet.randomPassword()
    @State private var resultURL: String?
    @State private var busy = false
    @State private var shareItem: ShareURLItem?

    private static func randomPassword() -> String {
        String(Int.random(in: 100000...999999))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("有效期") {
                    Picker("有效期", selection: $minutesChoice) {
                        Text("10 分钟").tag(10)
                        Text("1 小时").tag(60)
                        Text("今天内").tag(-1)
                        Text("自定义").tag(-2)
                    }
                    .pickerStyle(.segmented)
                    if minutesChoice == -2 {
                        HStack {
                            Text("分钟数")
                            Spacer()
                            TextField("30", text: $customMinutes)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                        }
                    }
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
                Section("访问密码") {
                    HStack {
                        TextField("至少 6 位", text: $password)
                            .keyboardType(.numberPad)
                        Button("换一个") {
                            password = Self.randomPassword()
                        }
                        .foregroundStyle(YangTheme.accent)
                    }
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
                if let resultURL {
                    Section("链接") {
                        Text(resultURL)
                            .font(.footnote)
                            .textSelection(.enabled)
                        Button("复制链接和密码") {
                            UIPasteboard.general.string =
                                "查看链接：\(resultURL)\n访问密码：\(password)"
                            toast.show("链接和密码已复制")
                        }
                        Button("分享…") {
                            shareItem = ShareURLItem(
                                text: "查看链接：\(resultURL)\n访问密码：\(password)")
                        }
                    }
                    .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                    .listRowSeparator(.hidden)
                }
                if !existing.isEmpty {
                    Section("已有链接") {
                        ForEach(existing) { share in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text(DeviceName.pretty(
                                        share.deviceName))
                                        .font(.subheadline
                                            .weight(.semibold))
                                    Text(share.url == nil
                                         ? "旧链接，请重新生成"
                                         : "至 \(RemoteView.dateText(share.expiresAt))")
                                        .font(.caption)
                                        .foregroundStyle(
                                            YangTheme.secondary)
                                }
                                Spacer(minLength: 0)
                                if let url = share.url,
                                   let password =
                                       share.password {
                                    Button("复制") {
                                        UIPasteboard.general
                                            .string =
                                            "查看链接：\(url)\n访问密码：\(password)"
                                        toast.show(
                                            "链接和密码已复制")
                                    }
                                    .foregroundStyle(
                                        YangTheme.accent)
                                }
                                Button("撤销",
                                       role: .destructive) {
                                    onRevoke(share)
                                }
                            }
                        }
                    }
                    .listRowBackground(Color.clear.glassCard(
                        radius: YangLayout.radiusRow))
                    .listRowSeparator(.hidden)
                }
                Section {
                    Button {
                        Task { await create() }
                    } label: {
                        Text(busy ? "生成中…" : "生成链接")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .disabled(busy)
                    .yangGlassButton(prominent: true)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .scrollContentBackground(.hidden)
            .background(YangBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .foregroundStyle(YangTheme.text)
            .tint(YangTheme.accent)
            .navigationTitle("分享 \(DeviceName.pretty(device.name))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.text])
                .yangThemeScheme()
        }
    }

    private var minutes: Int {
        switch minutesChoice {
        case -1:
            let end = Calendar.current.date(
                bySettingHour: 23, minute: 59, second: 0, of: Date())
                ?? Date()
            return max(1, Int(end.timeIntervalSinceNow / 60))
        case -2:
            return max(1, Int(customMinutes) ?? 30)
        default:
            return minutesChoice
        }
    }

    private func create() async {
        guard password.count >= 6 else {
            toast.show("访问密码至少 6 位")
            return
        }
        busy = true
        defer { busy = false }
        do {
            let object = try await YangAPI.json(
                "/api/remote/share", method: "POST",
                body: ["device_id": device.id,
                       "device_name": device.name,
                       "minutes": minutes,
                       "password": password])
            resultURL = object["url"] as? String
            if resultURL == nil {
                toast.show("生成失败，请稍后重试")
                YangAPI.diag("remote_share_create_failed",
                             "no url in response")
                return
            }
            YangAPI.diag("remote_share_created",
                         "minutes=\(minutes)")
            onCreated()
        } catch {
            toast.show("生成失败：" + YangAPI.friendly(error))
            YangAPI.diag("remote_share_create_failed",
                         YangAPI.friendly(error))
        }
    }
}

struct ShareURLItem: Identifiable {
    var text: String
    var id: String { text }
}


// MARK: - Android control (二级菜单, moved from 后台 2026-12-17)

/// Pairing + config status and the entry into 通知控制.
/// Kept behind one 「安卓控制」 row in the device list so the
/// remote page stays devices-only; 后台 keeps hard settings.
struct AndroidControlSheet: View {
    var toast: ToastCenter

    @Environment(\.dismiss) private var dismiss
    @State private var paired: Bool?
    @State private var pairedAt: Double = 0
    @State private var pairLoadFailed = false
    @State private var pending: Bool?
    @State private var loadFailed = false
    @State private var appliedAtMs: Double = 0
    @State private var updatedAtMs: Double = 0
    @State private var showSettings = false
    @State private var showLockSecret = false
    @State private var lockConfigured: Bool?

    private var appliedText: String {
        if pending == true {
            return "待安卓领取 · 保存于 "
                + RemoteView.dateText(updatedAtMs / 1000)
        }
        if appliedAtMs > 0 {
            return "已生效 · 安卓于 "
                + RemoteView.dateText(appliedAtMs / 1000) + " 应用"
        }
        if pending == false { return "已生效" }
        return loadFailed ? "读取失败" : "读取中…"
    }

    var body: some View {
        ZStack {
            YangBackground()
            VStack(spacing: 14) {
                header
                statusCard
                actionCard
                Spacer(minLength: 0)
            }
            .padding(.horizontal, YangLayout.margin)
            .padding(.top, 18)
            .padding(.bottom, 20)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(YangTheme.text)
        .tint(YangTheme.accent)
        .presentationDetents([.height(420)])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showSettings,
               onDismiss: { Task { await load() } }) {
            AndroidSettingsSheet(toast: toast)
                .yangThemeScheme()
        }
        .sheet(isPresented: $showLockSecret,
               onDismiss: { Task { await load() } }) {
            VStack(spacing: 0) {
                LockSecretView(toast: toast)
                Spacer(minLength: 0)
            }
            .padding(YangLayout.margin)
            .background(YangBackground())
            .presentationDetents([.medium])
            .yangThemeScheme()
        }
        .task {
            // Keep the pairing state honest while the sheet
            // is open (pairing may land via the + code entry
            // or on the Android side meanwhile).
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(
                    nanoseconds: 5_000_000_000)
            }
        }
    }

    /// Software pairing only — never "已连接", which would
    /// claim a live link this status does not prove.
    private var pairedHeaderText: String {
        switch paired {
        case .some(true): return "安卓软件已配对"
        case .some(false): return "安卓软件未配对"
        case .none:
            return pairLoadFailed
                ? "配对状态读取失败" : "配对状态读取中"
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(YangTheme.accent)
                .frame(width: 48, height: 48)
                .glassCard(radius: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text("安卓控制")
                    .font(.title3.weight(.bold))
                HStack(spacing: 6) {
                    Circle()
                        .fill(paired == true ? YangTheme.mintStrong
                              : paired == false
                                  ? Color.red.opacity(0.75)
                                  : YangTheme.secondary
                                      .opacity(0.55))
                        .frame(width: 7, height: 7)
                    Text(pairedHeaderText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            Spacer()
            Button("完成") { dismiss() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .glassCapsule()
                .buttonStyle(.plain)
        }
    }

    private var statusCard: some View {
        VStack(spacing: 0) {
            statusRow(icon: "link", title: "安卓软件配对",
                      value: paired == true
                        ? "已配对" + (pairedAt > 0
                            ? " · " + RemoteView.dateText(pairedAt) : "")
                        : paired == false
                            ? "未配对，返回远程页点 + 输四位码"
                            : pairLoadFailed
                                ? "读取失败，稍后自动重试"
                                : "读取中…")
            YangRowDivider(inset: 44)
            statusRow(icon: "checkmark.shield", title: "配置状态",
                      value: appliedText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private var actionCard: some View {
        VStack(spacing: 0) {
            Button { showSettings = true } label: {
                actionRow(icon: "bell.badge", title: "通知控制",
                          value: nil, prominent: true)
            }
            .buttonStyle(.plain)
            YangRowDivider(inset: 44)
            Button { showLockSecret = true } label: {
                actionRow(icon: "lock", title: "锁屏密码",
                          value: lockConfigured == true ? "已设置"
                              : lockConfigured == false ? "未设置" : nil,
                          prominent: false)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private func statusRow(icon: String, title: String,
                           value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(YangTheme.accentSky)
                .frame(width: 32, height: 32)
                .background(YangTheme.sky.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 10,
                                                 style: .continuous))
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 12)
            Text(value)
                .font(.caption)
                .foregroundStyle(YangTheme.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 11)
    }

    private func actionRow(icon: String, title: String,
                           value: String?,
                           prominent: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(prominent ? YangTheme.accent
                                 : YangTheme.secondary)
                .frame(width: 32, height: 32)
                .background((prominent ? YangTheme.mint
                             : YangTheme.sky).opacity(0.16),
                            in: RoundedRectangle(cornerRadius: 10,
                                                 style: .continuous))
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.text)
            Spacer()
            if let value {
                Text(value)
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(YangTheme.secondary.opacity(0.7))
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func load() async {
        if let config = try? await YangAPI.json(
            "/api/android/config", authorized: true) {
            loadFailed = false
            pending = config["pending"] as? Bool
            appliedAtMs = (config["applied_at"] as? NSNumber)?
                .doubleValue ?? 0
            updatedAtMs = (config["updated_at"] as? NSNumber)?
                .doubleValue ?? 0
        } else {
            loadFailed = true
        }
        if let secret = try? await YangAPI.json(
            "/api/agent/lock-secret", authorized: true) {
            lockConfigured = secret["configured"] as? Bool
                ?? secret["set"] as? Bool
        }
        // Only an explicit Bool counts as the pairing state;
        // a missing field or a failed read is 未知/读取失败，
        // never silently 已配对 or an endless 读取中.
        if let object = try? await YangAPI.json(
                "/api/devices/status", authorized: true),
           let value = object["android_paired"] as? Bool {
            paired = value
            pairLoadFailed = false
            pairedAt = (object["android_at"] as? NSNumber)?
                .doubleValue ?? 0
        } else {
            paired = nil
            pairLoadFailed = true
        }
    }
}

// MARK: - Android settings sheet

/// Android forwarding settings, synced through the cloud config
/// (GET/POST /api/android/config, same as the web backend's
/// 「安卓」section): master switch, title template, keyword
/// filter, long-alert keywords, per-app switches (app list
/// reported by the phone), the applied receipt Android reports back (`pending` /
/// `applied_at` in the config reply; the receipt itself is
/// POST /api/android/config/applied, Android-token only).
struct AndroidSettingsSheet: View {
    var toast: ToastCenter

    @Environment(\.dismiss) private var dismiss
    @State private var template = "{软件} · {标题}"
    @State private var keywordMode = "block"
    @State private var keywords: [String] = []
    @State private var longKeywords: [String] = []
    @State private var disabledApps: Set<String> = []
    @State private var apps: [AndroidApp] = []
    @State private var newKeyword = ""
    @State private var newLongKeyword = ""
    @State private var appSearch = ""
    @State private var enabled = true
    @State private var pending: Bool?
    @State private var appliedAtMs: Double = 0
    @State private var updatedAtMs: Double = 0
    @State private var status = "读取中…"
    @State private var saving = false

    struct AndroidApp: Identifiable {
        var pkg: String
        var name: String
        var system: Bool
        var id: String { pkg }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("通知转发") {
                    Toggle("通知总开关", isOn: Binding(
                        get: { enabled },
                        set: { value in
                            enabled = value
                            Task { await saveEnabled(value) }
                        }))
                        .tint(YangTheme.accent)
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)

                Section("通知模板") {
                    TextField("{软件} · {标题}", text: $template)
                    Text("可用占位：{软件}、{标题}、{内容}")
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)

                Section("关键词过滤") {
                    Picker("模式", selection: $keywordMode) {
                        Text("屏蔽含关键词").tag("block")
                        Text("只转发含关键词").tag("allow")
                    }
                    .pickerStyle(.segmented)
                    keywordEditor(title: "关键词", values: $keywords,
                                  draft: $newKeyword)
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)

                Section("长提醒关键词") {
                    keywordEditor(title: "长提醒", values: $longKeywords,
                                  draft: $newLongKeyword)
                    Text("含这些词的通知会重复提醒")
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)

                Section {
                    Button {
                        Task { await save() }
                    } label: {
                        Text(saving ? "保存中…" : "保存设置")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .disabled(saving)
                    .yangGlassButton(prominent: true)
                    Text(status.isEmpty ? appliedText : status)
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                Section("软件开关") {
                    TextField("搜索软件", text: $appSearch)
                    if apps.isEmpty {
                        Text(status == "读取中…"
                             ? "正在读取软件列表…"
                             : "暂无软件列表，打开安卓 YANG 后自动上报")
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                    }
                    appGroup("个人软件", system: false)
                    appGroup("系统软件", system: true)
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
            }
            .scrollContentBackground(.hidden)
            .background(YangBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .foregroundStyle(YangTheme.text)
            .tint(YangTheme.accent)
            .navigationTitle("安卓设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .task { await load() }
    }

    @ViewBuilder
    private func keywordEditor(title: String,
                               values: Binding<[String]>,
                               draft: Binding<String>) -> some View {
        ForEach(values.wrappedValue, id: \.self) { value in
            HStack {
                Text(value)
                Spacer()
                Button {
                    values.wrappedValue.removeAll { $0 == value }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(YangTheme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除 \(value)")
            }
        }
        HStack {
            TextField("添加\(title)", text: draft)
                .submitLabel(.done)
                .onSubmit { addKeyword(values, draft) }
            Button("添加") { addKeyword(values, draft) }
                .foregroundStyle(YangTheme.accent)
        }
    }

    private func addKeyword(_ values: Binding<[String]>,
                            _ draft: Binding<String>) {
        let value = draft.wrappedValue
            .trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        if !values.wrappedValue.contains(value) {
            values.wrappedValue.append(value)
        }
        draft.wrappedValue = ""
    }

    @ViewBuilder
    private func appGroup(_ title: String, system: Bool) -> some View {
        let query = appSearch.trimmingCharacters(in: .whitespaces)
            .lowercased()
        let items = apps.filter { app in
            app.system == system
                && (query.isEmpty
                    || app.name.lowercased().contains(query)
                    || app.pkg.lowercased().contains(query))
        }
        if !items.isEmpty {
            Text("\(title) · \(items.count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(YangTheme.secondary)
            ForEach(items) { app in
                HStack(spacing: 12) {
                    YangRemoteImage(
                        url: YangAPI.url(
                            "/api/icons/\(app.pkg).png"),
                        maxPixel: 102) {
                        YangTheme.aurora
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 9,
                                                style: .continuous))
                    Text(app.name)
                        .lineLimit(1)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { !disabledApps.contains(app.pkg) },
                        set: { on in
                            let before = disabledApps
                            if on {
                                disabledApps.remove(app.pkg)
                            } else {
                                disabledApps.insert(app.pkg)
                            }
                            Task {
                                await saveDisabledApps(
                                    revertingTo: before)
                            }
                        }))
                    .labelsHidden()
                }
            }
        }
    }

    /// Same wording as the web backend's applied-status line.
    private var appliedText: String {
        if pending == true {
            return "待安卓领取 · 保存于 \(Self.msText(updatedAtMs))"
        }
        if appliedAtMs > 0 {
            return "已生效 · 安卓于 \(Self.msText(appliedAtMs)) 应用"
        }
        return pending == false ? "已生效" : "读取中…"
    }

    private static func msText(_ ms: Double) -> String {
        guard ms > 0 else { return "" }
        return RemoteView.dateText(ms / 1000)
    }

    private func load() async {
        do {
            let config = try await YangAPI.json("/api/android/config",
                                                authorized: true)
            apply(config)
            status = ""
        } catch {
            status = "读取失败：" + YangAPI.friendly(error)
            YangAPI.diag("notify_config_load_failed",
                         YangAPI.friendly(error))
        }
        if let object = try? await YangAPI.json("/api/android/apps", authorized: true),
           let items = object["items"] as? [[String: Any]] {
            apps = items.compactMap { item in
                guard let pkg = item["pkg"] as? String else { return nil }
                return AndroidApp(
                    pkg: pkg,
                    name: item["name"] as? String ?? pkg,
                    system: item["system"] as? Bool == true)
            }
        } else if status.isEmpty {
            status = "软件列表读取失败"
        }
    }

    /// Status fields only: refreshing / toggling must not
    /// clobber template or keyword edits not yet saved.
    private func applyStatus(_ config: [String: Any]) {
        enabled = config["enabled"] as? Bool ?? enabled
        pending = config["pending"] as? Bool
        appliedAtMs = (config["applied_at"] as? NSNumber)?
            .doubleValue ?? 0
        updatedAtMs = (config["updated_at"] as? NSNumber)?
            .doubleValue ?? 0
    }

    private func apply(_ config: [String: Any]) {
        applyStatus(config)
        template = config["template"] as? String ?? template
        keywordMode = config["keyword_mode"] as? String ?? "block"
        keywords = config["keywords"] as? [String] ?? []
        longKeywords = config["long_keywords"] as? [String] ?? []
        disabledApps = Set(config["disabled_apps"] as? [String] ?? [])
    }

    private func save() async {
        guard !template.trimmingCharacters(
            in: .whitespaces).isEmpty else {
            status = "通知模板不能为空"
            return
        }
        saving = true
        defer { saving = false }
        do {
            let config = try await YangAPI.json(
                "/api/android/config", method: "POST",
                body: ["template": template
                        .trimmingCharacters(in: .whitespaces),
                       "keyword_mode": keywordMode,
                       "keywords": keywords,
                       "long_keywords": longKeywords,
                       "disabled_apps": Array(disabledApps)],
                authorized: true)
            apply(config)
            status = ""
            toast.show("已保存，安卓自动同步")
            YangAPI.diag("notify_config_saved")
        } catch {
            status = "保存失败：" + YangAPI.friendly(error)
            YangAPI.diag("notify_config_save_failed",
                         YangAPI.friendly(error))
        }
    }

    private func saveEnabled(_ value: Bool) async {
        do {
            let config = try await YangAPI.json(
                "/api/android/config", method: "POST",
                body: ["enabled": value], authorized: true)
            applyStatus(config)
            status = ""
            toast.show(value ? "通知转发已开启" : "通知转发已关闭")
        } catch {
            enabled = !value
            toast.show("保存失败：" + YangAPI.friendly(error))
            YangAPI.diag("notify_toggle_failed",
                         YangAPI.friendly(error))
        }
    }

    private func saveDisabledApps(
        revertingTo before: Set<String>) async {
        do {
            let config = try await YangAPI.json(
                "/api/android/config", method: "POST",
                body: ["disabled_apps": Array(disabledApps)],
                authorized: true)
            disabledApps = Set(config["disabled_apps"] as? [String] ?? [])
            pending = config["pending"] as? Bool
            appliedAtMs = (config["applied_at"] as? NSNumber)?
                .doubleValue ?? appliedAtMs
            updatedAtMs = (config["updated_at"] as? NSNumber)?
                .doubleValue ?? updatedAtMs
            status = ""
        } catch {
            // Revert: the toggle must not claim a state the
            // server never accepted.
            disabledApps = before
            status = "保存失败：" + YangAPI.friendly(error)
            YangAPI.diag("notify_config_save_failed",
                         YangAPI.friendly(error))
        }
    }
}
