import SwiftUI
import UIKit

/// Native Android agent surfaces, shared by the remote-control
/// page and the admin page (web admin retired 2026-12-15):
/// - `FirstStatusCapsule`: what First is doing on the Android
///   right now as one live capsule (no history list), fed by
///   `FirstStatusStore` long-polling GET /api/agent/status and
///   mirrored into the Live Activity / Dynamic Island.
/// - `LockSecretView`: set / change / clear the Android
///   lock-screen secret (iOS owner token only, never echoed).
enum AgentControl {
    /// One agent command; waits for the result and surfaces the
    /// phone-side error instead of failing mute.
    @discardableResult
    static func send(_ body: [String: Any],
                     wait: Int = 12) async throws -> [String: Any] {
        let view = try await YangAPI.json(
            "/api/agent/command?wait=\(wait)", method: "POST",
            body: body, authorized: true)
        if view["status"] as? String == "error" {
            throw YangAPI.APIError(
                message: view["error"] as? String ?? "安卓执行失败")
        }
        if view["status"] as? String != "done" {
            throw YangAPI.APIError(message: "安卓无响应")
        }
        return view
    }
}

// MARK: - First live status (capsule, no history)

/// Shared live state of what First is doing on the Android
/// right now. One long-poll loop for the whole app (started at
/// launch; iOS may suspend it in the background — no
/// keep-alive): the remote page renders it as a single capsule and
/// every change is mirrored into the Live Activity, so leaving
/// the app leaves the same status on the Dynamic Island.
/// History is deliberately not shown anywhere (2026-12-15 user
/// direction) — the server log stays server-side.
@MainActor
final class FirstStatusStore: ObservableObject {
    static let shared = FirstStatusStore()

    struct Item: Decodable {
        var id: String
        var type: String?
        var label: String?
        var detail: String?
        var source: String?
        var status: String?
        var createdMs: Double?
        enum CodingKeys: String, CodingKey {
            case id, type, label, detail, source, status
            case createdMs = "created_ms"
        }
        /// e.g. 打开应用 · 微信 / 滑动 / 解锁
        var title: String {
            let base = label ?? type ?? "指令"
            if let detail, !detail.isEmpty {
                return base + " · " + detail
            }
            return base
        }
    }

    private struct Status: Decodable {
        var wsConnected: Bool?
        var androidPaired: Bool?
        var busy: Bool?
        var current: Item?
        var signature: String?
        enum CodingKeys: String, CodingKey {
            case wsConnected = "ws_connected"
            case androidPaired = "android_paired"
            case busy, current, signature
        }
    }

    @Published private(set) var loaded = false
    @Published private(set) var failed = false
    @Published private(set) var wsConnected = false
    /// nil = server has not said yet; never default to paired,
    /// or the capsule claims a pairing that may not exist.
    @Published private(set) var androidPaired: Bool?
    @Published private(set) var current: Item?

    var busy: Bool { current != nil }

    /// Capsule / island line: current action while busy,
    /// otherwise the idle link state.
    var line: String {
        if let current { return current.title }
        if failed { return "状态读取失败" }
        if !loaded { return "读取中…" }
        if androidPaired == false {
            return "安卓软件未配对 · 去远程页点 + 输码"
        }
        if wsConnected { return "空闲 · 安卓在线" }
        return androidPaired == true
            ? "空闲 · 安卓未连接" : "安卓配对状态未知"
    }

    private var task: Task<Void, Never>?
    private var failures = 0

    func start() {
        guard task == nil else { return }
        task = Task { await poll() }
    }

    /// Long-poll: the server parks the request until the status
    /// signature changes (or ~15s), so updates land as they
    /// happen. limit=1 — history is never fetched for display.
    private func poll() async {
        var signature = ""
        while !Task.isCancelled {
            do {
                var path = "/api/agent/status?limit=1&wait=15"
                if !signature.isEmpty {
                    path += "&since=" + (signature
                        .addingPercentEncoding(
                            withAllowedCharacters:
                                .urlQueryAllowed) ?? "")
                }
                let status = try await YangAPI.decode(
                    Status.self, path, authorized: true)
                signature = status.signature ?? ""
                apply(status)
            } catch {
                if Task.isCancelled { return }
                failed = true
                failures += 1
                // Mid-operation outage: after ~3 misses the
                // capsule/island must stop claiming First is
                // still operating on stale state.
                if failures >= 3, current != nil {
                    current = nil
                    LiveActivityManager.shared.noteAgent(
                        busy: false, text: line, since: 0)
                    OngoingStore.shared.end(id: "agent")
                }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    private func apply(_ status: Status) {
        // Change-only assignment (5.2): the long-poll returns
        // at least every ~15s and every @Published set
        // re-rendered the capsule + shell.
        if !loaded { loaded = true }
        if failed { failed = false }
        failures = 0
        let ws = status.wsConnected == true
        if wsConnected != ws { wsConnected = ws }
        if androidPaired != status.androidPaired {
            androidPaired = status.androidPaired
        }
        let next = status.busy == true ? status.current : nil
        // Title too: the same command's detail changes as
        // it progresses, and id/status alone froze the line.
        var changed = false
        if next?.id != current?.id || next?.status != current?.status
            || next?.title != current?.title {
            current = next
            changed = true
        }
        guard changed else { return }
        LiveActivityManager.shared.noteAgent(
            busy: busy, text: line,
            since: current?.createdMs.map { $0 / 1000 } ?? 0)
        if busy {
            OngoingStore.shared.set(
                id: "agent", title: "First 操作中", detail: line,
                priority: 100, route: "remote")
        } else {
            OngoingStore.shared.end(id: "agent")
        }
    }
}

/// The one in-app status surface: a small live capsule, not a
/// card and not a history list. It stretches with a spring
/// whenever the line changes; while First is operating it
/// breathes (pulsing dot) and counts the elapsed seconds.
struct FirstStatusCapsule: View {
    @ObservedObject private var store = FirstStatusStore.shared
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .scaleEffect(store.busy && pulse ? 1.45 : 1)
                .opacity(store.busy && pulse ? 0.55 : 1)
            Text("First")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.text)
            Text(store.line)
                .font(.subheadline)
                .foregroundStyle(YangTheme.secondary)
                .lineLimit(1)
                .contentTransition(.opacity)
            if let current = store.current,
               let createdMs = current.createdMs, createdMs > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(Self.elapsed(createdMs / 1000))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(YangTheme.accent)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassCapsule(interactive: false)
        .animation(YangMotion.spring, value: store.line)
        .animation(YangMotion.spring, value: store.busy)
        .onAppear {
            store.start()
            pulse = true
        }
        .onChange(of: store.busy) { busy in
            // Restart the breathing cycle when busy flips;
            // the repeat-forever animation keys off pulse.
            pulse = false
            if busy {
                DispatchQueue.main.async { pulse = true }
            }
        }
        .animation(store.busy
                   ? .easeInOut(duration: 0.9)
                        .repeatForever(autoreverses: true)
                   : YangMotion.quick,
                   value: pulse)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("First \(store.line)")
    }

    private var dotColor: Color {
        if store.busy { return .orange }
        if store.failed || !store.loaded {
            return YangTheme.secondary.opacity(0.5)
        }
        return store.wsConnected
            ? YangTheme.accent : YangTheme.secondary.opacity(0.5)
    }

    private static func elapsed(_ since: Double) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince1970 - since))
        if seconds < 60 { return "\(seconds)s" }
        return "\(seconds / 60)分\(seconds % 60)秒"
    }
}

// MARK: - Lock-screen secret

struct LockSecretView: View {
    var toast: ToastCenter

    @State private var configured: Bool?
    @State private var kind = "pin"
    @State private var secret = ""
    @State private var busy = false
    @State private var confirmClear = false
    @State private var loadFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("锁屏密码")
                        .foregroundStyle(YangTheme.text)
                    Text(configured == true
                         ? "已设置 · 点解锁时自动使用，不回显"
                         : configured == false ? "未设置"
                         : loadFailed ? "读取失败"
                         : "读取中…")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                Spacer()
                if loadFailed, configured == nil {
                    Button("重试") { Task { await load() } }
                        .font(.subheadline)
                        .foregroundStyle(YangTheme.accent)
                        .yangGlassButton()
                }
                if configured == true {
                    Button("清除") { confirmClear = true }
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .yangGlassButton()
                }
            }
            Picker("类型", selection: $kind) {
                Text("PIN").tag("pin")
                Text("密码").tag("password")
                Text("图案").tag("pattern")
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                SecureField(kind == "pattern"
                            ? "按九宫格 0-8 顺序输入数字"
                            : "输入锁屏密码", text: $secret)
                    .keyboardType(kind == "password"
                                  ? .default : .numberPad)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassCard(radius: YangLayout.radiusRow, interactive: true)
                Button(configured == true ? "修改" : "保存") {
                    Task { await save() }
                }
                .font(.subheadline.weight(.semibold))
                .yangGlassButton(prominent: true)
                .disabled(busy || secret.isEmpty)
            }
            Text("加密保存在你的服务器，不回显。")
                .font(.caption)
                .foregroundStyle(YangTheme.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
        .task { await load() }
        .alert("清除锁屏密码？", isPresented: $confirmClear) {
            Button("清除", role: .destructive) {
                Task { await clear() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清除后 First 和这里的解锁按钮将无法自动解锁安卓。")
        }
    }

    private func load() async {
        loadFailed = false
        if let object = try? await YangAPI.json(
            "/api/agent/lock-secret", authorized: true) {
            configured = object["configured"] as? Bool
                ?? object["set"] as? Bool
            if let savedKind = object["kind"] as? String,
               ["pin", "password", "pattern"].contains(savedKind) {
                kind = savedKind
            }
        } else {
            loadFailed = true
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        let value = secret
        secret = ""
        do {
            let object = try await YangAPI.json(
                "/api/agent/lock-secret", method: "POST",
                body: ["kind": kind, "secret": value],
                authorized: true)
            configured = object["configured"] as? Bool ?? true
            toast.show("锁屏密码已保存")
        } catch {
            toast.show("保存失败：" + YangAPI.friendly(error))
            YangAPI.diag("lock_secret_save_failed",
                         YangAPI.friendly(error))
        }
    }

    private func clear() async {
        do {
            _ = try await YangAPI.json(
                "/api/agent/lock-secret", method: "POST",
                body: ["clear": true], authorized: true)
            configured = false
            toast.show("锁屏密码已清除")
        } catch {
            toast.show("清除失败：" + YangAPI.friendly(error))
        }
    }
}

/// Unified ongoing-task center (2026-12-15): anything in
/// progress — First operating the Android, photo backup,
/// drive upload/download, remote streaming — registers here.
/// In-app it renders as one floating capsule (top task by
/// priority, "+N" when merged); leaving the app, the same
/// state is on the Dynamic Island via LiveActivityManager.
/// Tasks end automatically on completion.
@MainActor
final class OngoingStore: ObservableObject {
    static let shared = OngoingStore()

    struct Task: Identifiable {
        var id: String
        var title: String
        var detail: String
        var progress: Double?
        var priority: Int
        /// Route the capsule tap opens: remote | drive
        var route: String
    }

    @Published private(set) var tasks: [String: Task] = [:]
    var top: Task? {
        tasks.values.max { $0.priority < $1.priority }
    }

    private var lastSetAt: [String: Date] = [:]

    func set(id: String, title: String, detail: String,
             progress: Double? = nil, priority: Int,
             route: String) {
        let clamped = progress.map { min(1, max(0, $0)) }
        // No-op / throttle (5.2): progress producers call
        // this per chunk/photo; every call re-rendered the
        // whole shell (ContentView observes this store)
        // and pushed a Live Activity update. Identical
        // state is dropped; progress-only updates land at
        // most twice a second unless finished.
        if let existing = tasks[id],
           existing.title == title,
           existing.priority == priority,
           existing.route == route {
            let delta = abs((existing.progress ?? -1)
                            - (clamped ?? -1))
            let finished = (clamped ?? 0) >= 1
            if existing.detail == detail, delta < 0.005 {
                return
            }
            if !finished,
               let last = lastSetAt[id],
               Date().timeIntervalSince(last) < 0.5,
               delta < 0.02 {
                return
            }
        }
        lastSetAt[id] = Date()
        tasks[id] = Task(id: id, title: title, detail: detail,
                         progress: clamped, priority: priority,
                         route: route)
        LiveActivityManager.shared.noteOngoing(
            id: id, title: title, detail: detail,
            progress: clamped, priority: priority)
    }

    func end(id: String) {
        lastSetAt[id] = nil
        guard tasks.removeValue(forKey: id) != nil else {
            return
        }
        LiveActivityManager.shared.endOngoing(id: id)
    }
}

/// Floating in-app capsule for the top ongoing task. Hidden
/// on the remote page for the agent task (FirstStatusCapsule
/// already shows it there) — handled by the caller.
struct OngoingCapsule: View {
    var task: OngoingStore.Task
    var count: Int
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(YangTheme.accent)
                Text(task.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                if !task.detail.isEmpty {
                    Text(task.detail)
                        .font(.subheadline)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(1)
                }
                if let progress = task.progress {
                    Text("\(Int(progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(YangTheme.accent)
                }
                if count > 1 {
                    Text("+\(count - 1)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassCapsule()
        }
        .buttonStyle(.plain)
        .animation(YangMotion.spring, value: task.detail)
        .animation(YangMotion.spring, value: task.progress)
        .accessibilityLabel("\(task.title) \(task.detail)")
    }
}
