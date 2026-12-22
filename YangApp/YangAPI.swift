import Foundation
import ImageIO
import SwiftUI
import UIKit

/// Single native client for the workbench server. Every screen talks
/// to the same HTTPS APIs the web pages use; there is no web view and
/// no JS bridge anymore.
///
/// Auth model (mirrors the server; web admin retired 2026-12-15):
/// - The paired iPhone device token lives in UserDefaults under
///   `yang-device-token` and is mirrored to the widget's app group.
/// - It is the ONLY owner credential: every request carries it as
///   `Authorization: Bearer`, and the server accepts backend /
///   drive / remote-relay calls from this iOS token alone (plus
///   the First agent token on agent endpoints). There is no web
///   session cookie anymore.
/// - The admin page is stricter: every entry runs Face ID first
///   and verifies the token with the server; the admin password
///   is only the bootstrap that (re)pairs this iPhone when no
///   valid token exists. Approving a pairing code likewise
///   always runs Face ID first.
enum YangAPI {
    static let base = YangNet.base
    static let tokenKey = "yang-device-token"
    static let faceMatchedKey = "yang-face-matched"
    static let faceLoginKey = "yang-face-login-enabled"

    /// 是否开启面容登录 (后台 → 安全). Default on; off means
    /// the gate is password-only and never auto-prompts Face ID.
    static var faceLoginEnabled: Bool {
        get {
            UserDefaults.standard.object(forKey: faceLoginKey)
                as? Bool ?? true
        }
        set { UserDefaults.standard.set(newValue, forKey: faceLoginKey) }
    }

    static var deviceToken: String? {
        let token = UserDefaults.standard.string(forKey: tokenKey)
        return (token?.isEmpty == false) ? token : nil
    }

    static var faceMatched: Bool {
        get {
            // Accept both the native Bool and the "1" the web page
            // used to write, so an upgraded install keeps its state.
            if UserDefaults.standard.bool(forKey: faceMatchedKey) {
                return true
            }
            return UserDefaults.standard.string(forKey: faceMatchedKey) == "1"
        }
        set { UserDefaults.standard.set(newValue, forKey: faceMatchedKey) }
    }

    static func saveDeviceToken(_ token: String) {
        guard !token.isEmpty else { return }
        UserDefaults.standard.set(token, forKey: tokenKey)
        UserDefaults(suiteName: "group.com.yang.workbench")?
            .set(token, forKey: tokenKey)
    }

    typealias APIError = YangNet.Error
    static var session: URLSession { YangNet.session }

    static func url(_ path: String) -> URL { YangNet.url(path) }

    /// S2 namespace: YangNet rewrites own-project legacy
    /// paths and blocks cross-project ones in singles;
    /// route its diag sink into the client log (deduped
    /// there, so a polling loop cannot flood it).
    private static func wireCrossProjectDiag() {
        if YangNet.onCrossProject == nil {
            YangNet.onCrossProject = { flavor, path, owner in
                YangAPI.diag("cross_project_blocked",
                             "\(flavor) \(path) owner=\(owner)")
            }
        }
    }

    static func request(_ path: String, method: String = "GET",
                        body: [String: Any]? = nil,
                        authorized: Bool = false) -> URLRequest {
        // Owner token rides on every request (public endpoints
        // ignore it); `authorized` documents call-site intent.
        _ = authorized
        wireCrossProjectDiag()
        return YangNet.request(path, method: method, body: body,
                               token: deviceToken)
    }

    static func friendly(_ error: Error) -> String {
        YangNet.friendly(error)
    }

    @discardableResult
    static func data(_ request: URLRequest,
                     cacheTTL: TimeInterval = 0,
                     retry: Bool = true) async throws -> Data {
        wireCrossProjectDiag()
        return try await YangNet.data(request,
                                      cacheTTL: cacheTTL,
                                      retry: retry)
    }

    static func json(_ path: String, method: String = "GET",
                     body: [String: Any]? = nil,
                     authorized: Bool = false,
                     cacheTTL: TimeInterval = 0)
        async throws -> [String: Any] {
        try await YangNet.json(
            request(path, method: method, body: body,
                    authorized: authorized),
            cacheTTL: cacheTTL)
    }

    static func decode<T: Decodable>(
        _ type: T.Type, _ path: String, method: String = "GET",
        body: [String: Any]? = nil,
        authorized: Bool = false,
        cacheTTL: TimeInterval = 0) async throws -> T {
        try await YangNet.decode(
            type,
            request(path, method: method, body: body,
                    authorized: authorized),
            cacheTTL: cacheTTL)
    }

    // MARK: - Aggregate bootstrap (7.0, optional server side)

    /// /api/bootstrap may not exist yet (server refactor is
    /// parallel): probe once per launch with a short timeout,
    /// remember a 404 for the session, and always fall back
    /// to the per-endpoint fetches. Expected shape when live:
    /// {capsule:{...}, settings:{...}, history:{items:[...]},
    ///  devices:{android_paired:...}} — any missing section
    /// simply falls back for that section.
    private static var bootstrapUnavailable = false

    static func bootstrap() async -> [String: Any]? {
        // Full-app aggregate only; singles fetch their own
        // project endpoints (S2 namespace would block it).
        guard YangFlavor.current.isFull else { return nil }
        guard !bootstrapUnavailable else { return nil }
        var probe = request("/api/bootstrap", authorized: true)
        probe.timeoutInterval = 4
        do {
            let object = try await YangNet.json(probe)
            let known = ["capsule", "settings", "history",
                         "devices"]
            guard known.contains(where: { object[$0] != nil })
            else {
                bootstrapUnavailable = true
                return nil
            }
            return object
        } catch let error as APIError {
            if error.status == 404 || error.status == 401 {
                bootstrapUnavailable = true
            }
            return nil
        } catch {
            return nil
        }
    }

    // MARK: - Owner token

    /// Last successful server-side token verification, so owner
    /// surfaces do not re-verify on every appearance.
    private static var verifiedAt: Date?
    /// Last verify failed on the network, not on the token:
    /// gates must say 网络异常， not 配对已失效.
    private(set) static var lastVerifyNetworkFailed = false

    /// Verify the paired token with the server (Face ID gate and
    /// owner surfaces). Cached for a minute.
    @discardableResult
    static func verifyToken(force: Bool = false) async -> Bool {
        guard deviceToken != nil else { return false }
        if !force, let verifiedAt,
           Date().timeIntervalSince(verifiedAt) < 60 {
            return true
        }
        do {
            // Shared auth probe: YangNet exempts whoami from
            // admin scope so every single's gate can verify
            // its own token; server must exempt it too.
            let ok = try await json("/api/admin/whoami",
                                    authorized: true)["ok"]
                as? Bool == true
            lastVerifyNetworkFailed = false
            if ok { verifiedAt = Date() }
            return ok
        } catch let error as APIError {
            // Transport failures are wrapped as APIError with
            // status 0 by data(); only a real HTTP answer
            // (401 etc.) means the pairing itself is dead.
            lastVerifyNetworkFailed = error.status == 0
            if error.status == 0 {
                YangAPI.diag("auth_verify_network_failed",
                             error.message)
            }
            return false
        } catch {
            lastVerifyNetworkFailed = true
            return false
        }
    }

    /// Owner surfaces (remote, drive): a valid paired token is
    /// enough (免密连接); false means the password bootstrap in
    /// AuthGateView is needed.
    static func ensureSession() async -> Bool {
        await verifyToken()
    }

    /// Bootstrap / re-pair this iPhone with the admin password
    /// typed inside the app. The server rate-limits attempts and
    /// returns a fresh iOS owner token; no web session is minted.
    /// 8.0 split: each single app pairs on its own; the
    /// server keys iOS tokens by app+bundle_id (cap 16) so
    /// re-pairing one app never kicks another.
    static var pairingBody: [String: Any] {
        ["kind": "ios",
         "app": YangFlavor.current.rawValue,
         "bundle_id": Bundle.main.bundleIdentifier ?? "",
         "name": UIDevice.current.name,
         "model": UIDevice.current.model]
    }

    static func passwordLogin(_ password: String) async throws {
        var body = pairingBody
        body["password"] = password
        let object = try await json(
            "/api/device/register", method: "POST",
            body: body)
        guard let token = object["token"] as? String, !token.isEmpty
        else { throw APIError(message: "配对失败") }
        saveDeviceToken(token)
        verifiedAt = Date()
    }

    /// One-time ticket for LAN-direct Android connection: the
    /// Android phone verifies + consumes it server-side before
    /// accepting the LAN WebSocket. The paired iOS token
    /// authorizes issuing.
    static func lanTicket() async throws -> String {
        let object = try await json("/api/lan/ticket", method: "POST",
                                    authorized: true)
        guard let ticket = object["ticket"] as? String,
              !ticket.isEmpty else {
            throw APIError(message: "获取直连票据失败")
        }
        return ticket
    }

    /// Rotate this iPhone's owner token (current token authorizes).
    static func registerDevice() async throws {
        let object = try await json("/api/device/register",
                                    method: "POST",
                                    body: pairingBody,
                                    authorized: true)
        guard let token = object["token"] as? String, !token.isEmpty
        else { throw APIError(message: "配对失败") }
        saveDeviceToken(token)
        verifiedAt = Date()
    }

    /// 修改后台密码： server verifies the old password against
    /// its stored hash and stores the new hash; the paired
    /// owner token is untouched.
    static func changeAdminPassword(old: String,
                                    new: String) async throws {
        _ = try await json("/api/admin/password", method: "POST",
                           body: ["old_password": old,
                                  "new_password": new],
                           authorized: true)
    }

    /// Client diagnostics: key events across modules are kept
    /// in a local log (no sensitive content: event names, file
    /// names/sizes, error text only — never tokens, passwords,
    /// message bodies) and mirrored to the server best-effort.
    /// The user can also upload the whole local log manually
    /// from 设置 → 上传诊断， so a silent on-device failure is
    /// diagnosable server-side instead of guessed at.
    private static let diagLock = NSLock()
    private static var lastDiag: [String: Date] = [:]

    static func diag(_ event: String, _ detail: String = "") {
        // Identical events within a minute collapse into one:
        // polling loops (history, sync, relay) must not flood
        // the local log or the server mirror.
        let key = event + "\u{1}" + detail
        diagLock.lock()
        let now = Date()
        if let last = lastDiag[key],
           now.timeIntervalSince(last) < 60 {
            diagLock.unlock()
            return
        }
        lastDiag[key] = now
        if lastDiag.count > 200 {
            lastDiag = lastDiag.filter {
                now.timeIntervalSince($0.value) < 60
            }
        }
        diagLock.unlock()
        DiagLog.record(event, detail)
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"]
            as? String ?? ""
        // Central layer rewrites to /api/<project>/diag/
        // client in singles; full keeps /api/diag/client.
        var request = request("/api/diag/client", method: "POST",
                              body: ["event": event,
                                     "detail": detail,
                                     "version": version])
        request.timeoutInterval = 10
        Task.detached(priority: .utility) {
            _ = try? await data(request)
        }
    }

    private static let impact = UIImpactFeedbackGenerator(
        style: .light)

    static func haptic() {
        // Always on (5.0: settings toggle removed).
        impact.impactOccurred()
        impact.prepare()
    }
}

/// Face ID gate shown by the admin page on every entry, and by
/// owner surfaces when this iPhone has no valid paired token
/// (then the admin password bootstraps pairing, in-app only).
struct AuthGateView: View {
    var title: String
    /// Admin: always verify (Face ID first). Others: only reached
    /// when the silent token exchange already failed.
    var requireFace = false
    var onUnlocked: () -> Void

    @State private var password = ""
    @State private var status = ""
    @State private var busy = false
    @State private var triedFace = false

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image("YangLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(Circle())
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(YangTheme.text)
            Text(status.isEmpty ? hint : status)
                .font(.subheadline)
                .foregroundStyle(YangTheme.secondary)
                .multilineTextAlignment(.center)
            if YangAPI.deviceToken != nil && YangAPI.faceLoginEnabled {
                Button {
                    Task { await tryFace() }
                } label: {
                    Label("面容验证", systemImage: "faceid")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.text)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .glassCapsule()
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
            HStack(spacing: 10) {
                SecureField("后台密码", text: $password)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { Task { await tryPassword() } }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassCapsule()
                Button("进入") { Task { await tryPassword() } }
                    .font(.subheadline.weight(.semibold))
                    .yangGlassButton(prominent: true)
                    .disabled(busy || password.isEmpty)
            }
            .frame(maxWidth: 360)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 24)
        .task {
            // Matched face unlocks in one glance, like the web gate.
            guard !triedFace else { return }
            triedFace = true
            if requireFace && YangAPI.faceLoginEnabled {
                await tryFace()
            }
        }
    }

    private var hint: String {
        if YangAPI.deviceToken == nil {
            return "输入后台密码配对本机"
        }
        if YangAPI.lastVerifyNetworkFailed {
            return "网络异常，检查连接后重试"
        }
        return YangAPI.faceLoginEnabled
            ? "面容或后台密码" : "输入后台密码"
    }

    private func tryFace() async {
        guard !busy, YangAPI.deviceToken != nil
        else { return }
        busy = true
        status = "正在验证面容…"
        let ok = await FaceAuth.authenticate(reason: "进入\(title)")
        if ok, await YangAPI.verifyToken(force: true) {
            // A passed face + paired token is a matched face; this
            // also carries the old web localStorage match over.
            YangAPI.faceMatched = true
            busy = false
            onUnlocked()
        } else {
            busy = false
            YangAPI.diag("auth_gate_failed",
                         !ok ? "face" : YangAPI
                             .lastVerifyNetworkFailed
                             ? "network" : "token")
            status = !ok ? "面容验证未通过，请用密码进入"
                : YangAPI.lastVerifyNetworkFailed
                    ? "网络异常，检查连接后重试"
                    : "本机配对已失效，请用后台密码重新配对"
        }
    }

    private func tryPassword() async {
        guard !busy, !password.isEmpty else { return }
        busy = true
        status = "正在验证…"
        do {
            try await YangAPI.passwordLogin(password)
            busy = false
            password = ""
            onUnlocked()
        } catch {
            busy = false
            status = YangAPI.friendly(error)
            YangAPI.diag("auth_password_failed", status)
        }
    }
}

/// Shared page chrome for the native tool pages: back capsule,
/// title, trailing actions — the same language as the home header.
/// 8.1: `onBack` is optional — a single app's root page passes
/// nil and shows no back button at all (it is its own product,
/// not a sub-page); only full-app sub-pages pass a back action.
/// Root pages put their own settings gear in `trailing`
/// (NativeSettingsGearButton).
struct NativePageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String? = nil
    var onBack: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            if let onBack {
                Button {
                    YangAPI.haptic()
                    onBack()
                } label: {
                    // 48pt hit area around the 38pt glass
                    // circle: a light tap anywhere on/near
                    // the button must go back, not only a
                    // precise hit on the chevron glyph
                    // (glass material alone does not
                    // reliably take the touch).
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15,
                                      weight: .semibold))
                        .foregroundStyle(YangTheme.text)
                        .frame(width: 38, height: 38)
                        .glassCapsule()
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .layoutPriority(0)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, YangLayout.margin)
        .padding(.vertical, 8)
        // Same 900pt column as page content: the header
        // must not stretch wider than the page under it.
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
    }
}

extension NativePageHeader where Trailing == EmptyView {
    init(title: String, onBack: @escaping () -> Void) {
        self.init(title: title, onBack: onBack) { EmptyView() }
    }

    /// Root page with nothing on the right: no back button.
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle,
                  onBack: nil) { EmptyView() }
    }
}

/// The one settings entry of a single app: gear capsule in
/// its root page header (44pt hit area). Replaces the old
/// floating gear that opened full-app settings.
struct NativeSettingsGearButton: View {
    var action: () -> Void

    var body: some View {
        Button {
            YangAPI.haptic()
            action()
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(YangTheme.text)
                .frame(width: 38, height: 38)
                .glassCapsule()
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设置")
    }
}

/// Transient bottom toast, matching the web pages' toast.
struct ToastView: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(YangTheme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .glassCapsule()
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Toast state helper, graded: errors stay longer and are
/// never overwritten by a routine notice right after them;
/// identical repeats collapse instead of re-popping.
@MainActor
final class ToastCenter: ObservableObject {
    enum Level { case info, success, error }

    @Published var text: String?
    private var task: Task<Void, Never>?
    private var lastMessage = ""
    private var lastShownAt = Date.distantPast
    private var lastLevel: Level = .info

    func show(_ message: String, level: Level? = nil) {
        let level = level ?? Self.infer(message)
        let now = Date()
        // Dedup: same text within 4s is one notice, even if
        // the first already hid.
        if message == lastMessage,
           now.timeIntervalSince(lastShownAt) < 4 { return }
        // Priority: a fresh error keeps the floor; a success
        // or info landing within 1.5s must not bury it.
        if text != nil, lastLevel == .error, level != .error,
           now.timeIntervalSince(lastShownAt) < 1.5 { return }
        lastMessage = message
        lastShownAt = now
        lastLevel = level
        text = message
        task?.cancel()
        let seconds: UInt64 = level == .error
            ? 4_200_000_000 : 2_600_000_000
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds)
            guard !Task.isCancelled else { return }
            self?.text = nil
        }
    }

    private static func infer(_ message: String) -> Level {
        let errors = ["失败", "异常", "超时", "断开", "中断",
                      "连不上", "已失效", "不能为空", "至少",
                      "未通过", "太频繁", "没有权限",
                      "未上传", "无法", "不存在"]
        if errors.contains(where: message.contains) {
            return .error
        }
        let done = ["已保存", "已完成", "完成", "已复制",
                    "已删除", "已撤销", "已收藏", "已开启",
                    "已关闭", "已解锁", "已记", "已创建",
                    "已重命名", "已加密", "已解密", "已同步",
                    "已允许", "已移到", "已配对", "已加入"]
        if done.contains(where: message.contains) {
            return .success
        }
        return .info
    }
}

extension View {
    func toastOverlay(_ center: ToastCenter) -> some View {
        overlay(alignment: .bottom) {
            if let text = center.text {
                ToastView(text: text)
                    .padding(.bottom, 28)
            }
        }
        .animation(YangMotion.page, value: center.text)
    }
}

/// Local diagnostics log: append-only JSON lines in Documents,
/// capped, uploaded manually from Settings or mirrored per
/// event by YangAPI.diag. No sensitive content by contract:
/// callers pass event names, file names/sizes, error text.
enum DiagLog {
    private static let queue = DispatchQueue(
        label: "yang.diag", qos: .utility)
    private static var fileURL: URL {
        FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("yang-diag.jsonl")
    }

    static func record(_ event: String, _ detail: String = "") {
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"]
            as? String ?? ""
        let entry: [String: Any] = [
            "at": Int(Date().timeIntervalSince1970),
            "event": String(event.prefix(60)),
            "detail": String(detail.prefix(500)),
            "version": version,
        ]
        guard let data = try? JSONSerialization.data(
                withJSONObject: entry) else { return }
        queue.async {
            let url = fileURL
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.write(Data("\n".utf8))
                try? handle.close()
            } else {
                try? (data + Data("\n".utf8)).write(to: url)
            }
            // Cap at ~512 KB: keep the newest half.
            if let size = (try? FileManager.default
                    .attributesOfItem(atPath: url.path)[.size]
                    as? NSNumber)?.intValue, size > 512 * 1024,
               let all = try? Data(contentsOf: url) {
                let tail = all.suffix(256 * 1024)
                if let newline = tail.firstIndex(of: 0x0A) {
                    try? tail[tail.index(after: newline)...]
                        .write(to: url)
                }
            }
        }
    }

    /// Device/app snapshot attached to every manual
    /// upload: model, iOS, version, storage, pairing and
    /// channel state — no tokens or message content.
    static func snapshot() -> [String: Any] {
        let info = Bundle.main.infoDictionary
        let free = (try? FileManager.default
            .attributesOfFileSystem(
                forPath: NSHomeDirectory())[.systemFreeSize]
            as? NSNumber)?.int64Value ?? 0
        return [
            "model": UIDevice.current.model,
            "system": UIDevice.current.systemName + " "
                + UIDevice.current.systemVersion,
            "version": info?["CFBundleShortVersionString"]
                as? String ?? "",
            "build": info?["CFBundleVersion"] as? String ?? "",
            "free_bytes": free,
            "paired": UserDefaults.standard.string(
                forKey: "yang-device-token") != nil,
            "android_channel":
                LANManager.shared.androidChannelText,
            "badge": UIApplication.shared
                .applicationIconBadgeNumber,
            "battery": UIDevice.current.batteryLevel,
            "low_power": ProcessInfo.processInfo
                .isLowPowerModeEnabled,
        ]
    }

    /// Upload the whole local log; returns event count sent.
    @discardableResult
    static func upload() async throws -> Int {
        let text = (try? String(contentsOf: fileURL,
                                encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").suffix(500)
        let events: [[String: Any]] = lines.compactMap { line in
            (try? JSONSerialization.jsonObject(
                with: Data(line.utf8))) as? [String: Any]
        }
        var request = YangAPI.request(
            "/api/diag/client", method: "POST",
            body: ["event": "manual_upload",
                   "detail": "events=\(events.count)",
                   "snapshot": snapshot(),
                   "events": events])
        request.timeoutInterval = 30
        _ = try await YangAPI.data(request)
        return events.count
    }
}


/// Small remote images (notification avatars, Android app
/// icons): memory cache + ImageIO downsample to display
/// size, decoded off the main thread. `AsyncImage` here
/// re-downloaded and full-size-decoded on every list
/// scroll pass (5.2).
enum YangImageCache {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    private static let lock = NSLock()
    private static var inflight: [String: Task<UIImage?, Never>] = [:]

    static func image(url: URL, maxPixel: CGFloat = 160) async -> UIImage? {
        let key = url.absoluteString + "|\(Int(maxPixel))"
        if let hit = memory.object(forKey: key as NSString) {
            return hit
        }
        lock.lock()
        if let existing = inflight[key] {
            lock.unlock()
            return await existing.value
        }
        let task = Task<UIImage?, Never> {
            // Owner token only ever goes to our own server;
            // external avatar CDNs get a plain request.
            let data: Data?
            if url.host == YangAPI.base.host {
                var request = YangAPI.request(url.absoluteString)
                request.timeoutInterval = 15
                data = try? await YangAPI.data(request)
            } else {
                var request = URLRequest(url: url)
                request.timeoutInterval = 15
                data = try? await YangNet.session
                    .data(for: request).0
            }
            guard let data,
                  let image = downsample(data, maxPixel: maxPixel)
            else { return nil }
            memory.setObject(
                image, forKey: key as NSString,
                cost: Int(image.size.width * image.size.height) * 4)
            return image
        }
        inflight[key] = task
        lock.unlock()
        defer {
            lock.lock()
            if inflight[key] == task { inflight[key] = nil }
            lock.unlock()
        }
        return await task.value
    }

    /// Decode at display size via ImageIO; never materialise
    /// a multi-megapixel original for a 42pt avatar.
    static func downsample(_ data: Data,
                           maxPixel: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithData(
                data as CFData, options as CFDictionary)
        else { return UIImage(data: data) }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(
                source, 0, thumbOptions as CFDictionary)
        else { return UIImage(data: data) }
        return UIImage(cgImage: cg)
    }
}

/// Drop-in cached image for rows; placeholder while loading.
struct YangRemoteImage<Placeholder: View>: View {
    var url: URL?
    var maxPixel: CGFloat = 160
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: url?.absoluteString) {
            guard let url else { return }
            image = await YangImageCache.image(
                url: url, maxPixel: maxPixel)
        }
    }
}
