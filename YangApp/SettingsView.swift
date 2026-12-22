import SwiftUI
import Photos
import CoreLocation
import UserNotifications
import UIKit
import AVFoundation
import Speech

/// Settings = this product only (8.1). Full keeps the whole
/// page （后台 / 备份存储 / 键盘 / 通知方式 / 沉浸 / 常亮 /
/// 剪贴板 / 关于）; each single keeps only its own items plus
/// 关于（配对状态 / 版本 / 体检 / 诊断）at the very bottom,
/// titled after its product （云空间设置等）— no entry, copy
/// or probe of another module, and no item repeated from
/// the product's home page (e.g. the notify channel switch
/// lives on the notify home page, its per-source push
/// control lives here).
/// Entering the page checks for an update by itself; a red
/// dot after the version number is the only signal, and
/// tapping the version row downloads it.
struct SettingsView: View {
    @ObservedObject var store: HomeStore
    /// Full only: jump to 后台. Singles never show that
    /// entry (the admin single's root page is the backend).
    var onOpenAdmin: () -> Void = {}

    private let flavor = YangFlavor.current

    @Environment(\.dismiss) private var dismiss
    @AppStorage("yang-immersive") private var immersive = false
    @AppStorage("yang-keep-awake") private var keepAwake = false
    @State private var updateStatus = ""
    /// Set by the automatic check on entry when the server has
    /// a newer build; drives the red dot and the row tap.
    @State private var availableUpdate: (version: String, url: URL)?
    @State private var downloadingUpdate = false
    @State private var shareItem: ShareItem?
    @State private var notificationStatus = "…"
    /// Bumped on become-active so permission rows re-read
    /// after a trip to system Settings (onAppear does not
    /// fire again when the sheet was already up).
    @State private var permissionTick = 0
    /// Feedback that must be visible inside the sheet; the
    /// home capsule transient is hidden behind it.
    @State private var permissionHint = ""
    @State private var diagStatus = ""
    @State private var uploadingDiag = false
    @State private var healthStatus = ""
    @State private var checkingHealth = false
    /// Read-only pairing verdict for the 关于 card: local
    /// device token presence first (the same signal the
    /// diagnostics snapshot reports), refined on appear by
    /// the existing server token verification. No pairing
    /// flow lives here.
    @State private var pairingStatus =
        YangAPI.deviceToken == nil ? "未配对" : "已配对"

    private var locationStatus: String {
        _ = permissionTick
        let manager = CLLocationManager()
        let base: String
        switch manager.authorizationStatus {
        case .authorizedAlways: base = "始终允许"
        case .authorizedWhenInUse: base = "使用时允许"
        case .denied, .restricted: return "已拒绝"
        default: return "未设置"
        }
        return manager.accuracyAuthorization == .reducedAccuracy
            ? base + " · 大致位置" : base
    }

    private func refreshNotificationStatus() {
        UNUserNotificationCenter.current()
            .getNotificationSettings { settings in
                let text: String
                switch settings.authorizationStatus {
                case .authorized, .ephemeral: text = "已允许"
                case .provisional: text = "静默允许"
                case .denied: text = "已拒绝"
                default: text = "未设置"
                }
                DispatchQueue.main.async { notificationStatus = text }
            }
    }

    /// A revoked token reads 未配对 once the server says
    /// so; a network failure keeps the local-token verdict
    /// instead of falsely claiming the pairing is gone.
    private func refreshPairingStatus() {
        guard YangAPI.deviceToken != nil else {
            pairingStatus = "未配对"
            return
        }
        Task { @MainActor in
            if await YangAPI.verifyToken() {
                pairingStatus = "已配对"
            } else if !YangAPI.lastVerifyNetworkFailed {
                pairingStatus = "未配对"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                YangBackground()
                ScrollView {
                    LazyVStack(spacing: YangLayout.sectionGap) {
                        flavorCards
                        aboutCard
                    }
                    .padding(.horizontal, YangLayout.margin)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .foregroundStyle(YangTheme.text)
            .tint(YangTheme.accent)
            .navigationTitle(flavor.settingsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .yangGlassButton(prominent: true)
                }
            }
        }
        .onAppear {
            if flavor.isFull || flavor == .notify {
                refreshNotificationStatus()
            }
            if flavor == .notify {
                // Source switches must show server truth,
                // not the all-enabled default of an
                // unloaded rule set.
                store.fetchSettings()
            }
            refreshPairingStatus()
            checkForUpdate()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didBecomeActiveNotification)) { _ in
            permissionTick += 1
            if flavor.isFull || flavor == .notify {
                refreshNotificationStatus()
            }
            checkForUpdate()
        }
        .onChange(of: store.transient) { transient in
            // Failures from this sheet's own controls
            // （来源规则保存失败 / bell toggle) land on the
            // home capsule or toast, which this sheet
            // covers; mirror them here, never silent.
            if let transient,
               transient.contains("失败")
                || transient.contains("系统通知") {
                permissionHint = transient
            }
        }
        .presentationDetents([.large])
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
                .yangThemeScheme()
        }
    }

    // MARK: - Cards

    /// Cards above 关于， per product. Anything not listed
    /// for a flavor does not exist in its settings — no
    /// hidden rows, no other module's copy, nothing
    /// repeated from the home page:
    /// full 后台+备份存储 / 本机（通知方式·沉浸·常亮·
    /// 剪贴板）; cloud 备份存储； remote 常亮+剪贴板；
    /// notify 来源推送控制 （通道开关在通知主页顶部，
    /// 不重复）; keyboard/honor/accounting/admin 关于
    /// only — their product settings live on their own
    /// pages （键盘内布局/候选/语音/词库/工具栏、荣耀
    /// 导入/日报/离线、记账分类/预算/导出、后台硬设置）,
    /// never duplicated here.
    @ViewBuilder
    private var flavorCards: some View {
        switch flavor {
        case .full:
            entriesCard
            localCard
        case .cloud:
            VStack(spacing: 0) { storageRow }
                .yangGroupedCard()
        case .remote:
            SettingsSection("远程") {
                keepAwakeRow
            }
        case .notify:
            SettingsSection("来源推送控制") {
                ForEach(Array(NotificationsView.ruleSources
                                  .enumerated()),
                        id: \.offset) { index, rule in
                    if index > 0 { SettingsRowDivider() }
                    sourceRuleRow(source: rule.0,
                                  label: rule.1,
                                  symbol: rule.2)
                }
                permissionHintRow
            }
        case .keyboard, .honor, .accounting, .admin:
            EmptyView()
        }
    }

    /// Full only: 后台 / 备份存储 entries. 输入法 is a
    /// separate app (8.2) -- no keyboard entry here.
    private var entriesCard: some View {
        VStack(spacing: 0) {
            SettingsActionRow("后台",
                              symbol: "slider.horizontal.3") {
                onOpenAdmin()
            }
            SettingsRowDivider()
            storageRow
        }
        .yangGroupedCard()
    }

    private var storageRow: some View {
        NavigationLink {
            StorageView()
        } label: {
            entryLabel("备份存储", symbol: "externaldrive.fill")
        }
        .buttonStyle(.plain)
    }

    private func entryLabel(_ title: String,
                            symbol: String) -> some View {
        HStack(spacing: 12) {
            SettingsRowIcon(symbol: symbol)
            Text(title)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(
                    YangTheme.secondary.opacity(0.7))
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// Full 本机 card: notification channel + display
    /// switches. Bark (default) is lock-screen push with
    /// no keep-alive; YANG is the in-app list. No
    /// keep-alive toggles either way (2026-12-18).
    private var localCard: some View {
        SettingsSection("本机") {
            notificationModeRow
            permissionHintRow
            SettingsRowDivider()
            SettingsToggleRow("沉浸模式",
                              symbol: "rectangle.inset.filled",
                              isOn: $immersive)
            SettingsRowDivider()
            keepAwakeRow
        }
    }

    @ViewBuilder
    private var permissionHintRow: some View {
        if !permissionHint.isEmpty {
            Text(permissionHint)
                .font(.footnote)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity,
                       alignment: .leading)
                .padding(.bottom, 10)
        }
    }

    private var keepAwakeRow: some View {
        SettingsToggleRow("屏幕常亮", symbol: "sun.max.fill",
                          isOn: $keepAwake)
            .onChange(of: keepAwake) { value in
                UIApplication.shared.isIdleTimerDisabled = value
            }
    }

    /// One per-source push switch, same logic the full
    /// sheet's 来源规则 card uses: optimistic toggle via
    /// `store.setPushRule`, which rolls back to server
    /// truth and reports 推送规则保存失败 on failure —
    /// mirrored into this sheet by `permissionHintRow`.
    private func sourceRuleRow(source: String,
                               label: String,
                               symbol: String) -> some View {
        SettingsToggleRow(label, symbol: symbol, isOn: Binding(
            get: { store.pushRules[source]?.enabled != false },
            set: { store.setPushRule(source: source,
                                     enabled: $0) }))
    }

    /// Full only （本机 card): tappable Bark / YANG
    /// segmented choice. The notify single switches
    /// channel at the top of its home page instead, so
    /// its settings never repeat this row.
    private var notificationModeRow: some View {
        HStack(spacing: 12) {
            SettingsRowIcon(symbol: "bell.badge.fill")
            Text("通知方式")
            Spacer(minLength: 8)
            Picker("通知方式", selection: Binding(
                get: { store.notificationsMode },
                set: { store.setNotificationsMode($0) })) {
                Text("Bark").tag("bark")
                Text("YANG").tag("yang")
            }
            .pickerStyle(.segmented)
            .frame(width: 150)
            .accessibilityLabel("通知方式")
        }
        .padding(.vertical, 10)
    }

    private var microphoneStatus: String {
        _ = permissionTick
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return "已允许"
        case .denied: return "已拒绝"
        default: return "未设置"
        }
    }

    private var speechStatus: String {
        _ = permissionTick
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return "已允许"
        case .denied, .restricted: return "已拒绝"
        default: return "未设置"
        }
    }

    private var photoStatus: String {
        _ = permissionTick
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: return "已允许"
        case .limited: return "部分允许"
        case .denied, .restricted: return "已拒绝"
        default: return "未设置"
        }
    }

    private var aboutCard: some View {
        SettingsSection("关于") {
            Button {
                startUpdate()
            } label: {
                HStack(spacing: 12) {
                    SettingsRowIcon(symbol: "info.circle.fill")
                    Text("版本")
                    Spacer()
                    Text(versionText)
                        .foregroundStyle(YangTheme.secondary)
                    if availableUpdate != nil {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                    }
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(availableUpdate == nil
                ? "版本 \(versionText)"
                : "版本 \(versionText)，有新版本，点按更新")
            if !updateStatus.isEmpty {
                Text(updateStatus)
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
            }
            Button {
                runHealthCheck()
            } label: {
                HStack(spacing: 12) {
                    SettingsRowIcon(symbol: "heart.text.square.fill")
                    Text("一键体检")
                    Spacer()
                    if checkingHealth {
                        ProgressView()
                    }
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(checkingHealth)
            if !healthStatus.isEmpty {
                Text(healthStatus)
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
            }
            SettingsRowDivider()
            Button {
                uploadDiagnostics()
            } label: {
                HStack(spacing: 12) {
                    SettingsRowIcon(symbol: "stethoscope")
                    Text("上传诊断")
                    Spacer()
                    if uploadingDiag {
                        ProgressView()
                    }
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(uploadingDiag)
            if !diagStatus.isEmpty {
                Text(diagStatus)
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
            }
            SettingsRowDivider()
            HStack(spacing: 12) {
                SettingsRowIcon(symbol: "link")
                Text("配对状态")
                Spacer()
                Text(pairingStatus)
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("配对状态，\(pairingStatus)")
        }
    }

    /// One-tap health check, trimmed to this product:
    /// every line is a plain verdict with its latency, and
    /// no flavor probes another module (keyboard never
    /// checks notifications/backup/Android, etc.). Full
    /// keeps the whole set.
    private func runHealthCheck() {
        checkingHealth = true
        healthStatus = "正在体检…"
        Task { @MainActor in
            var lines: [String] = []
            func probe(_ name: String, _ path: String,
                       authorized: Bool = false) async {
                let start = Date()
                do {
                    _ = try await YangAPI.json(
                        path, authorized: authorized)
                    let ms = Int(Date()
                        .timeIntervalSince(start) * 1000)
                    lines.append("✓ \(name) · \(ms)ms")
                } catch {
                    lines.append("✗ \(name) · "
                        + YangAPI.friendly(error))
                }
            }
            await probe("服务器", "/api/health")
            await probe("更新通道", flavor.updatePath)
            switch flavor {
            case .full:
                await probe("通知记录", "/api/push/history",
                            authorized: true)
                await probe("备份存储", "/api/storage/status",
                            authorized: true)
                lines.append("定位 · " + locationStatus
                             + " · 通知 · " + notificationStatus
                             + " · 相册 · " + photoStatus)
            case .keyboard:
                lines.append("语言模型 · 完全离线（内置词库与规则）")
                lines.append("语音 · 系统端上识别（不转联网）")
                lines.append("麦克风 · " + microphoneStatus
                             + " · 语音识别 · " + speechStatus)
            case .cloud:
                await probe("备份存储", "/api/storage/status",
                            authorized: true)
                lines.append("相册 · " + photoStatus)
            case .remote:
                await probe("远程通道", "/api/remote/shares",
                            authorized: true)
            case .honor:
                await probe("荣耀知识库", "/api/honor/stats",
                            authorized: true)
            case .accounting:
                await probe("记账数据", "/api/accounting",
                            authorized: true)
            case .notify:
                await probe("通知记录", "/api/push/history",
                            authorized: true)
                lines.append("通知方式 · "
                    + (store.notificationsMode == "yang"
                       ? "YANG" : "Bark")
                    + " · 系统通知 · " + notificationStatus)
            case .admin:
                break
            }
            if flavor.isFull || flavor == .cloud {
                let free = (try? FileManager.default
                    .attributesOfFileSystem(
                        forPath: NSHomeDirectory())[.systemFreeSize]
                    as? NSNumber)?.int64Value ?? 0
                lines.append("本机可用空间 · "
                    + ByteCountFormatter.string(
                        fromByteCount: free,
                        countStyle: .file))
            }
            healthStatus = lines.joined(separator: "\n")
            checkingHealth = false
            YangAPI.diag("health_check_done",
                         lines.joined(separator: "; "))
        }
    }

    /// Manual diagnostics upload: the whole local event log
    /// (no sensitive content) goes to the server so First can
    /// locate on-device failures from evidence.
    private func uploadDiagnostics() {
        uploadingDiag = true
        diagStatus = "正在上传诊断…"
        Task {
            do {
                let count = try await DiagLog.upload()
                diagStatus = count == 0
                    ? "暂无诊断记录"
                    : "诊断已上传（\(count) 条），"
                        + "告诉 First 即可排查"
            } catch {
                diagStatus = "诊断上传失败："
                    + YangAPI.friendly(error)
            }
            uploadingDiag = false
        }
    }

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
            as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"]
            as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    /// Automatic check when the settings page opens. Silent
    /// when already current or unreachable — the red dot is
    /// the only outcome, no button and no status text.
    /// completion: true = newer build available,
    /// false = already current, nil = check failed. The
    /// on-appear call passes none and stays silent.
    private func checkForUpdate(
        force: Bool = false,
        completion: ((Bool?) -> Void)? = nil) {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
            as? String ?? "0"
        let currentBuild = Int(Bundle.main.infoDictionary?["CFBundleVersion"]
            as? String ?? "") ?? 0
        Task { @MainActor in
            // Manual tap always re-hits the channel: the old
            // 1h cache made a just-published build invisible
            // ("already latest") for up to an hour. The
            // silent on-appear check caches only 60s.
            if force {
                YangNet.invalidateCache(
                    pathPrefix: flavor.updatePath)
            }
            guard let info = try? await YangAPI.json(
                    flavor.updatePath,
                    cacheTTL: force ? 0 : 60),
                  let version = info["version"] as? String,
                  let urlText = info["url"] as? String,
                  let url = URL(string: urlText) else {
                DiagLog.record("settings_update_check_failed")
                completion?(nil)
                return
            }
            // Build decides first: 1.0 (1000) must beat
            // 8.3 (830) after the version reset, where a
            // plain version-string compare would say older.
            let remoteBuild = (info["version_code"] as? NSNumber)?.intValue
                ?? Int(info["version_code"] as? String ?? "") ?? 0
            let newer = remoteBuild > 0
                ? remoteBuild > currentBuild
                : version.compare(current, options: .numeric)
                    == .orderedDescending
            availableUpdate = newer
                ? (version: version, url: url) : nil
            completion?(newer)
        }
    }

    /// Tapping the version row (red dot showing) downloads the
    /// new IPA and hands it to the system share sheet so the
    /// user can pick their signing app.
    private func startUpdate() {
        guard !downloadingUpdate else { return }
        guard let update = availableUpdate else {
            // No red dot: a tap re-checks and says so, instead
            // of doing nothing whether current or unreachable.
            updateStatus = "正在检查更新…"
            checkForUpdate(force: true) { newer in
                switch newer {
                case .some(true):
                    updateStatus = "发现新版本 "
                        + (availableUpdate?.version ?? "")
                        + "，点按版本号下载"
                case .some(false):
                    updateStatus = "已是最新版本（"
                        + versionText + "）"
                case .none:
                    updateStatus = "检查失败，点按版本号重试"
                }
            }
            return
        }
        downloadingUpdate = true
        updateStatus = "发现新版本 \(update.version)，正在下载…"
        var downloadRequest = URLRequest(url: update.url)
        downloadRequest.cachePolicy =
            .reloadIgnoringLocalCacheData
        YangNet.downloadSession.downloadTask(with: downloadRequest) {
            file, response, _ in
            // Without the status check an error page would be
            // saved and shared as if it were the IPA.
            guard let file,
                  (response as? HTTPURLResponse)?.statusCode == 200 else {
                DiagLog.record("settings_update_download_failed")
                DispatchQueue.main.async {
                    downloadingUpdate = false
                    updateStatus = "下载失败，点按版本号重试"
                }
                return
            }
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                        flavor.ipaFileName)
            try? FileManager.default.removeItem(at: destination)
            do {
                try FileManager.default.moveItem(at: file,
                                                 to: destination)
                DispatchQueue.main.async {
                    downloadingUpdate = false
                    updateStatus = "下载完成，选择签名软件打开"
                    shareItem = ShareItem(url: destination)
                }
            } catch {
                DispatchQueue.main.async {
                    downloadingUpdate = false
                    updateStatus = "下载失败，点按版本号重试"
                }
            }
        }.resume()
    }
}

// MARK: - Shared glass rows

/// One glass card per group over `YangBackground`; rows are
/// separated by hairlines instead of Form's grouped chrome.
private struct SettingsSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            YangSectionTitle(title)
            VStack(spacing: 0) { content() }
                .yangGroupedCard()
        }
    }
}

private struct SettingsRowDivider: View {
    var body: some View {
        // Inset to the text column, past the icon chip.
        YangRowDivider(inset: 42)
    }
}

private struct SettingsRowIcon: View {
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

private struct SettingsToggleRow: View {
    var title: String
    var symbol: String
    @Binding var isOn: Bool

    init(_ title: String, symbol: String, isOn: Binding<Bool>) {
        self.title = title
        self.symbol = symbol
        self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                SettingsRowIcon(symbol: symbol)
                Text(title)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct SettingsActionRow: View {
    var title: String
    var symbol: String
    var action: () -> Void

    init(_ title: String, symbol: String,
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SettingsRowIcon(symbol: symbol)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(YangTheme.secondary.opacity(0.7))
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Wrapper instead of a retroactive `extension URL: Identifiable`,
/// which can collide with conformances from other modules.
private struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items,
                                 applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController,
                                context: Context) {}
}
