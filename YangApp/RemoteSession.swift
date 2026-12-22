import CryptoKit
import Foundation
import UIKit

/// Native remote-control connection. Three transports, one
/// protocol (the same JSON control + binary-JPEG framing the
/// web page used):
/// - Relay: wss://113.44.75.227/api/remote/ws in the remote
///   single, wss://113.44.75.227/tools/remote/ws in full
///   (legacy path kept for compatibility), authenticated by
///   the iOS owner token in the handshake. `hello` lists
///   devices; the owner connects to own devices with no password.
/// - P2P direct (Android, off-LAN): `connect(to:)` first tries
///   UDP hole punching — STUN against the server, p2p_offer /
///   p2p_answer signaling over the relay socket (which stays
///   up for the device list), ephemeral P-256 + AES-GCM data
///   plane in P2PTransport. Any failure before the peer locks
///   and answers `connect` falls back to the relay connect
///   automatically, with one "P2P未通，已切换中继" toast; once
///   connected over P2P, a drop returns to the list instead of
///   relay-reconnecting (that would re-prompt consent).
/// - LAN direct (Windows): ws://<host>:<port>/ to a
///   Bonjour-discovered client, `connect` carries its access code.
/// - LAN direct (Android): fetch a one-time ticket from the server,
///   ws://<host>:8770/, `lan_hello` {ticket} first; the phone
///   verifies + consumes the ticket server-side and replies
///   `device`, then `connect` waits for the sharing consent and
///   `connected` + binary frames follow. A direct attempt that
///   fails before `device` (unreachable, ticket rejected, timeout)
///   falls back to the relay for the same device_id automatically;
///   a refused consent does not (the relay would only re-prompt).
/// Input events are normalized coordinates (0...1): tap / swipe for
/// Android, mouse_down/move/up + tap (button 0 left / 2 right) +
/// key/combo/wheel for Windows, global back/home/recents for
/// Android. Viewer rotation sends set_display {width, height,
/// orientation} asking a Windows machine to switch resolution. Frames arrive as binary
/// JPEG (over P2P: reassembled from fragments, latest frame
/// only) and are published as UIImage, latest only. Latency is
/// the WebSocket ping/pong round trip, or the UDP ping/pong
/// round trip while mode is .p2p, shown in statsText.
@MainActor
final class RemoteSession: NSObject, ObservableObject {
    struct Device: Identifiable, Equatable {
        var id: String
        var name: String
        var kind: String
        var screenW: Int?
        var screenH: Int?
        var busy: Bool
        var standby: Bool
        var sameNetwork: Bool

        var kindLabel: String { kind == "android" ? "安卓" : "Windows" }
        var stateLabel: String {
            if busy { return "查看中" }
            if standby { return "在线 · 点击连接" }
            return "可连接"
        }
    }

    /// One physical machine can register twice (old + new client
    /// instance, or a device_id change after an update): same
    /// kind + name + screen collapses to one card, preferring the
    /// LAN-reachable / actively sharing / latest registration.
    static func deduped(_ list: [Device]) -> [Device] {
        var order: [String] = []
        var best: [String: (index: Int, device: Device)] = [:]
        for (index, device) in list.enumerated() {
            let key = device.kind + "|" + device.name
                .trimmingCharacters(in: .whitespaces).lowercased()
                + "|\(device.screenW ?? 0)x\(device.screenH ?? 0)"
            func score(_ d: Device, _ i: Int) -> Int {
                (d.sameNetwork ? 8 : 0) + (d.busy ? 4 : 0)
                    + (d.standby ? 0 : 2) + (i > 0 ? 1 : 0)
            }
            if let current = best[key] {
                if score(device, index) >= score(current.device,
                                                 current.index) {
                    best[key] = (index, device)
                }
            } else {
                order.append(key)
                best[key] = (index, device)
            }
        }
        return order.compactMap { best[$0]?.device }
    }

    /// Live control channel. `.p2p` keeps the relay socket up
    /// underneath (device list + signaling); only control and
    /// frames move to UDP. `.lan` replaces the relay socket.
    enum Mode { case relay, lan, p2p }

    /// Android LAN handshake stage; failures before `awaitingConsent`
    /// (i.e. before the phone answered `device`) fall back to relay.
    private enum LANPhase {
        case idle, fetchingTicket, awaitingDevice, awaitingConsent
    }

    /// P2P attempt stage. Failures up to `punching` fall back
    /// to the relay; from `awaitingConnected` the phone has
    /// the `connect` (consent may be on screen), so a failure
    /// returns to the list rather than re-asking via relay —
    /// same rule as the LAN consent stage.
    private enum P2PPhase {
        case idle, stun, awaitingAnswer, punching
        case awaitingConnected, connected
    }

    @Published var devices: [Device] = []
    @Published var connected: Device?
    @Published var connectingName: String?
    /// Stage text while connecting (direct / consent / fallback).
    @Published var connectingHint: String?
    @Published var frame: UIImage?
    @Published var statsText = ""
    /// Structured readouts for the viewer's top info bar
    /// (在线 / 延迟 / 分辨率 / 帧率 in one strip); statsText
    /// stays for the side panel's combined line.
    @Published private(set) var latencyMs: Double?
    @Published private(set) var fps: Int?
    /// Cumulative frame traffic since `resetTraffic()` (the
    /// manual-streaming switch in 安卓控制 shows this so the
    /// owner can see what the live picture costs).
    // Not @Published (5.2): these incremented per frame
    // and re-rendered the whole viewer chrome at frame
    // rate; nothing displays them live.
    var totalFrameBytes = 0
    var totalFrameCount = 0
    @Published var relayOnline = false
    /// One-shot message for the page toast.
    @Published var message: String?

    @Published private(set) var mode: Mode = .relay
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var pingTimer: Timer?
    private var wantsRelay = false
    private var lanCode = ""
    private var lanKind = "windows"
    private var lanDeviceId: String?
    private var lanTicket: String?
    private var lanPhase: LANPhase = .idle
    /// Bumped whenever a LAN attempt is superseded, so a late
    /// ticket fetch cannot open a socket for a stale attempt.
    private var lanGeneration = 0
    private var handshakeTimer: Task<Void, Never>?
    /// device_id to connect via relay once its device list arrives.
    private var pendingFallbackId: String?
    private var fallbackTimer: Task<Void, Never>?
    private var frameCount = 0
    private var frameBytes = 0
    private var statsAt = Date()
    private var fpsText = ""
    private var pingSeq = 0
    private var pingInFlightAt: Date?
    private var waitTimer: Task<Void, Never>?
    private var retriedAuth = false
    /// Latest-only frame decode: while one JPEG decodes off the
    /// main actor, newer arrivals replace the pending data
    /// instead of queueing stale frames behind the decode.
    private var pendingFrameData: Data?
    private var decodingFrame = false
    private var frameEpoch = 0
    // P2P attempt/session state (transport owns the socket,
    // key and locked peer; this side owns the flow).
    private var p2p: P2PTransport?
    private var p2pDevice: Device?
    private var p2pPhase: P2PPhase = .idle
    /// Bumped whenever a P2P attempt is superseded or torn
    /// down, so late answers/packets/timers cannot act on a
    /// stale attempt (same idea as lanGeneration).
    private var p2pGeneration = 0
    private var p2pDeadlineTask: Task<Void, Never>?
    private var p2pHelloTask: Task<Void, Never>?
    private var p2pWatchdogTask: Task<Void, Never>?
    /// Reliable control resends, by seq; the task is the
    /// 500ms resend loop, cancelled by control_ack.
    private var p2pPendingControls: [UInt32: Task<Void, Never>] = [:]
    private var p2pPendingOrder: [UInt32] = []
    /// Incoming control seqs already applied (the peer
    /// resends until acked; apply once, ack every time).
    private var p2pSeenControlSeqs: Set<UInt32> = []
    private var p2pSeenControlOrder: [UInt32] = []
    private var p2pLastPacketAt: Date?
    /// Frame reassembly: only the newest frame seq is kept;
    /// an incomplete older frame is discarded whole.
    private var p2pFrameSeq: UInt32?
    private var p2pFrameFragCount: UInt16 = 0
    private var p2pFrameFrags: [UInt16: Data] = [:]
    private var p2pFrameBytes = 0
    private var p2pFrameDone = false

    private func clearFrame() {
        frameEpoch += 1
        pendingFrameData = nil
        frame = nil
    }

    // MARK: - Relay

    func startRelay() {
        wantsRelay = true
        // .p2p keeps the relay socket underneath, so it is
        // reopened the same way; only .lan replaced it.
        guard mode != .lan, task == nil else { return }
        openRelay()
    }

    /// Pull-to-refresh on the device list: reconnect a dead
    /// relay socket instead of only reloading share links.
    func retryRelay() {
        wantsRelay = true
        if mode != .lan, task == nil {
            openRelay()
        }
    }

    /// Active device-list refresh (after code pairing):
    /// re-hello on the live relay socket so the server
    /// re-sends `devices`; reconnect only if it is down.
    /// The LAN side needs nothing — Bonjour updates itself.
    func refreshDevices() {
        wantsRelay = true
        guard mode != .lan else { return }
        if task == nil {
            openRelay()
        } else {
            send(["type": "hello"])
        }
    }

    /// Reopen the relay with the current token (after
    /// pairing minted a fresh one): the old socket was
    /// opened unauthenticated / with the dead token.
    func restartRelay() {
        wantsRelay = true
        retriedAuth = false
        guard mode != .lan else { return }
        closeSocket()
        relayOnline = false
        openRelay()
    }

    func stop() {
        wantsRelay = false
        lanGeneration += 1
        handshakeTimer?.cancel()
        handshakeTimer = nil
        fallbackTimer?.cancel()
        fallbackTimer = nil
        pendingFallbackId = nil
        lanPhase = .idle
        teardownP2P(sendBye: true)
        mode = .relay
        closeSocket()
        connected = nil
        connectingName = nil
        connectingHint = nil
        clearFrame()
        relayOnline = false
        resetStats()
    }

    private func openRelay() {
        // Reopening the relay under a live P2P session (it
        // dropped while UDP carried the picture) must not
        // relabel the channel as relay.
        if mode != .p2p { mode = .relay }
        // Remote single speaks the per-project namespace;
        // full keeps the legacy relay path. The socket is
        // built here, outside YangNet, so this is the one
        // place that picks the form.
        let relayURL = YangFlavor.current == .remote
            ? "wss://113.44.75.227/api/remote/ws"
            : "wss://113.44.75.227/tools/remote/ws"
        var request = URLRequest(url: URL(string: relayURL)!)
        if let token = YangAPI.deviceToken {
            request.setValue("Bearer " + token,
                             forHTTPHeaderField: "Authorization")
        }
        open(request)
    }

    /// Owner connect: no device password (session already proven).
    /// An Android reached through the relay list first tries
    /// P2P direct (the same-WiFi case never lands here — the
    /// LAN entry handles it); `allowP2P: false` is the relay
    /// fallback path itself, which must not loop back into
    /// another P2P attempt.
    func connect(to device: Device, allowP2P: Bool = true) {
        // Socket down (relay reconnecting): sending into the
        // void used to hang on 等待画面 for the full 30s.
        guard task != nil else {
            message = "正在连接服务器，请稍后重试"
            retryRelay()
            return
        }
        pendingFallbackId = nil
        fallbackTimer?.cancel()
        fallbackTimer = nil
        lanPhase = .idle
        // A fresh connect supersedes any P2P attempt/session.
        teardownP2P(sendBye: true)
        if mode == .p2p { mode = .relay }
        if allowP2P, device.kind == "android", mode == .relay {
            startP2P(to: device)
            return
        }
        relayConnect(to: device)
    }

    /// The original relay connect, also the P2P/LAN fallback.
    private func relayConnect(to device: Device) {
        connectingName = device.name
        connectingHint = nil
        clearFrame()
        resetStats()
        send(["type": "connect", "device_id": device.id])
        armWaitTimer(kind: device.kind)
    }

    func disconnectViewer() {
        lanGeneration += 1
        handshakeTimer?.cancel()
        handshakeTimer = nil
        fallbackTimer?.cancel()
        fallbackTimer = nil
        pendingFallbackId = nil
        lanPhase = .idle
        waitTimer?.cancel()
        if p2p != nil {
            // P2P attempt or session: bye + control disconnect
            // over UDP (teardownP2P), and no WS `disconnect` —
            // the relay never carried this session and stays
            // online for the device list.
            teardownP2P(sendBye: true)
            mode = .relay
            connected = nil
            connectingName = nil
            connectingHint = nil
            clearFrame()
            resetStats()
            if wantsRelay, task == nil { openRelay() }
            return
        }
        send(["type": "disconnect"])
        connected = nil
        connectingName = nil
        connectingHint = nil
        clearFrame()
        resetStats()
        if mode == .lan {
            // LAN socket is one session; return to the relay list.
            closeSocket()
            mode = .relay
            if wantsRelay { openRelay() }
        }
    }

    // MARK: - LAN direct

    private static func lanURL(_ device: LANManager.Device) -> URL? {
        // IPv6 literals need brackets in a URL authority, and a
        // zone id (%en0) must be percent-encoded to parse.
        var authority = device.host
        if authority.contains(":") && !authority.hasPrefix("[") {
            authority = "[" + authority.replacingOccurrences(
                of: "%", with: "%25") + "]"
        }
        return URL(string: "ws://\(authority):\(device.port)/")
    }

    /// Windows direct: password code in `connect`, as before.
    func connectLAN(_ device: LANManager.Device, code: String) {
        wantsRelay = true
        lanGeneration += 1
        teardownP2P(sendBye: true)
        closeSocket()
        mode = .lan
        lanKind = "windows"
        lanDeviceId = device.deviceId
        lanTicket = nil
        lanPhase = .awaitingConsent
        lanCode = code
        connectingName = device.name
        connectingHint = nil
        clearFrame()
        resetStats()
        guard let url = Self.lanURL(device) else {
            message = "局域网地址无效"
            connectingName = nil
            lanPhase = .idle
            mode = .relay
            openRelay()
            return
        }
        open(URLRequest(url: url))
        armWaitTimer(kind: "windows")
    }

    /// Android direct: server ticket -> lan_hello -> device ->
    /// connect (consent) -> connected + frames. No password; the
    /// ticket proves the owner, consent stays on the phone.
    /// `relayDeviceId`: the relay twin's id when this LAN
    /// device was recognised as that relay device (the TXT
    /// device_id may be stale/missing); it is what the relay
    /// fallback connects to if the direct path fails.
    func connectLANAndroid(_ device: LANManager.Device,
                           relayDeviceId: String? = nil) {
        // LAN direct channel
        // (speed first): fetch the ticket while the relay
        // socket stays up, and only swap sockets once the
        // ticket is in hand — a ticket failure then falls
        // back to the relay list instantly instead of paying
        // a full relay reconnect first.
        wantsRelay = true
        teardownP2P(sendBye: true)
        if mode == .p2p { mode = .relay }
        lanKind = "android"
        lanDeviceId = relayDeviceId ?? device.deviceId
        lanTicket = nil
        lanPhase = .fetchingTicket
        lanGeneration += 1
        let generation = lanGeneration
        connectingName = device.name
        connectingHint = "局域网直连中…"
        clearFrame()
        resetStats()
        armHandshakeTimer(generation: generation)
        Task { [weak self] in
            let ticket = await Self.fetchTicket()
            guard let self, self.lanGeneration == generation,
                  self.lanPhase == .fetchingTicket else { return }
            guard let ticket, let url = Self.lanURL(device) else {
                self.fallbackToRelay()
                return
            }
            self.closeSocket()
            self.mode = .lan
            self.lanTicket = ticket
            self.lanPhase = .awaitingDevice
            self.open(URLRequest(url: url))
        }
    }

    private static func fetchTicket() async -> String? {
        if let ticket = try? await YangAPI.lanTicket() {
            return ticket
        }
        // Session may have expired while the page was open; the
        // device token mints a fresh one, then retry once.
        guard await YangAPI.ensureSession() else { return nil }
        return try? await YangAPI.lanTicket()
    }

    /// Ticket fetch + socket open + `device` reply must land
    /// quickly on a LAN; past that, relay is the better path.
    /// Consent wait is separate (armWaitTimer, 30s).
    private func armHandshakeTimer(generation: Int) {
        handshakeTimer?.cancel()
        handshakeTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled, let self,
                  self.lanGeneration == generation,
                  self.lanKind == "android",
                  self.connected == nil,
                  self.lanPhase == .fetchingTicket
                    || self.lanPhase == .awaitingDevice
            else { return }
            self.fallbackToRelay()
        }
    }

    /// Direct failed before the phone answered: reconnect through
    /// the relay and connect to the same device_id once the relay
    /// device list arrives.
    private func fallbackToRelay() {
        lanGeneration += 1
        handshakeTimer?.cancel()
        handshakeTimer = nil
        waitTimer?.cancel()
        // Ticket-stage failure: the relay socket was never
        // swapped out, so fall back on it directly (speed)
        // instead of reconnecting the relay from scratch.
        let relayAlive = mode == .relay && task != nil
        if !relayAlive {
            closeSocket()
            mode = .relay
        }
        lanPhase = .idle
        lanTicket = nil
        connected = nil
        clearFrame()
        resetStats()
        guard wantsRelay else {
            connectingName = nil
            connectingHint = nil
            return
        }
        guard let deviceId = lanDeviceId, !deviceId.isEmpty else {
            // No device_id at all: cannot match the relay list.
            connectingName = nil
            connectingHint = nil
            message = "局域网直连失败，请重试"
            if !relayAlive { openRelay() }
            return
        }
        if relayAlive,
           let match = devices.first(where: { $0.id == deviceId }) {
            message = "直连失败，已切换中继"
            connect(to: match, allowP2P: false)
            return
        }
        pendingFallbackId = deviceId
        connectingHint = "直连失败，正在通过中继连接…"
        message = "直连失败，已切换中继"
        if relayAlive {
            send(["type": "hello"])
        } else {
            openRelay()
        }
        armPendingFallbackTimer(
            failureMessage: "局域网直连失败，服务器上也没找到这台设备")
    }

    /// A relay fallback is waiting for its device to appear
    /// in the relay list; give up after 10s instead of
    /// spinning on the connecting screen forever.
    private func armPendingFallbackTimer(failureMessage: String) {
        fallbackTimer?.cancel()
        fallbackTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self,
                  self.pendingFallbackId != nil else { return }
            self.pendingFallbackId = nil
            self.connectingName = nil
            self.connectingHint = nil
            self.message = failureMessage
        }
    }

    // MARK: - Input

    /// WebSocket send (relay or LAN socket): signaling and
    /// session control. Input goes through sendInput, which
    /// routes to UDP while mode is .p2p.
    func send(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(
                withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { return }
        task?.send(.string(text)) { _ in }
    }

    /// One input/control event to the controlled end:
    /// reliable UDP control in P2P mode, WebSocket otherwise.
    private func sendInput(_ object: [String: Any]) {
        if mode == .p2p {
            sendP2PControl(object)
        } else {
            send(object)
        }
    }

    func tap(x: Double, y: Double) {
        sendInput(["type": "tap", "x": x, "y": y])
    }

    func swipe(x1: Double, y1: Double, x2: Double, y2: Double,
               durationMs: Int) {
        sendInput(["type": "swipe", "x1": x1, "y1": y1, "x2": x2,
                   "y2": y2, "duration": max(80, durationMs)])
    }

    func mouse(_ type: String, x: Double, y: Double, button: Int = 0) {
        sendInput(["type": type, "button": button, "x": x, "y": y])
    }

    func wheel(delta: Int, deltaX: Int = 0,
               x: Double, y: Double) {
        var object: [String: Any] = ["type": "wheel",
                                     "delta": delta, "x": x, "y": y]
        if deltaX != 0 { object["delta_x"] = deltaX }
        sendInput(object)
    }

    /// Ask the controlled Windows machine to switch its display
    /// to this size (viewer rotated): portrait 768x1024,
    /// landscape 1024x768, or the viewport ratio clamped to
    /// 3:4...4:3. The controlled end may answer with
    /// display_changed {screen:{w,h}} (handled below).
    func requestDisplaySize(width: Int, height: Int,
                            orientation: String) {
        sendInput(["type": "set_display", "width": width,
                   "height": height, "orientation": orientation])
    }

    func key(_ key: String) {
        sendInput(["type": "key", "key": key, "code": key])
    }

    func combo(_ combo: String) {
        sendInput(["type": "combo", "combo": combo])
    }

    func global(_ action: String) {
        sendInput(["type": "global", "action": action])
    }

    // MARK: - Socket plumbing

    private func open(_ request: URLRequest) {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config,
                                 delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: request)
        // Frames can be a few hundred KB; the default 1 MB cap is
        // close enough to drop a detailed Windows screen.
        task.maximumMessageSize = 8 * 1024 * 1024
        self.task = task
        task.resume()
        pingTimer?.invalidate()
        // 1s ping doubles as keepalive and the latency
        // readout (fresher 延迟 number, faster dead-link
        // detection; one ping in flight at a time).
        let timer = Timer(timeInterval: 1, repeats: true) {
            [weak self] _ in
            Task { @MainActor in self?.sendPingNow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pingTimer = timer
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            await self?.receiveLoop(task)
        }
    }

    private func closeSocket() {
        receiveTask?.cancel()
        receiveTask = nil
        pingTimer?.invalidate()
        pingTimer = nil
        pingInFlightAt = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }

    /// One ping at a time; a pong that never arrives (peer without
    /// ping support) must not wedge the readout forever, so a ping
    /// older than 4s may be superseded and its late pong ignored.
    /// In P2P mode the ping rides UDP instead (payload is the
    /// send time in ms, echoed by pong; the watchdog also
    /// pings once a second so latency and liveness survive a
    /// relay-socket drop, which kills this timer).
    private func sendPingNow() {
        if mode == .p2p {
            sendP2PPing()
            return
        }
        guard let task else { return }
        if let sentAt = pingInFlightAt,
           Date().timeIntervalSince(sentAt) < 2 {
            return
        }
        pingSeq += 1
        let seq = pingSeq
        let sentAt = Date()
        pingInFlightAt = sentAt
        task.sendPing { [weak self] error in
            Task { @MainActor in
                guard let self, self.pingSeq == seq,
                      self.task === task else { return }
                self.pingInFlightAt = nil
                guard error == nil else { return }
                let rtt = Date().timeIntervalSince(sentAt) * 1000
                // Light smoothing so the readout doesn't jitter.
                self.latencyMs = self.latencyMs.map {
                    $0 * 0.7 + rtt * 0.3
                } ?? rtt
                self.composeStats()
            }
        }
    }

    private func resetStats() {
        frameCount = 0
        frameBytes = 0
        statsAt = Date()
        fpsText = ""
        latencyMs = nil
        fps = nil
        statsText = ""
    }

    private func composeStats() {
        var parts: [String] = []
        if !fpsText.isEmpty { parts.append(fpsText) }
        if let latencyMs {
            parts.append("延迟 \(Int(latencyMs.rounded()))ms")
        }
        let text = parts.joined(separator: " · ")
        if statsText != text { statsText = text }
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) async {
        while !Task.isCancelled, self.task === task {
            do {
                let message = try await task.receive()
                guard self.task === task else { return }
                switch message {
                case .data(let data):
                    handleFrame(data)
                case .string(let text):
                    handleText(text)
                @unknown default:
                    break
                }
            } catch {
                guard self.task === task else { return }
                handleSocketEnd()
                return
            }
        }
    }

    private func handleSocketEnd() {
        // Android direct died before `device` (unreachable, or the
        // phone closed after rejecting the ticket): relay instead.
        if mode == .lan, lanKind == "android", connected == nil,
           lanPhase == .awaitingDevice {
            fallbackToRelay()
            return
        }
        // The relay socket is only signaling + device list
        // under a P2P attempt/session: its drop must not tear
        // down the UDP picture. Reopen it underneath (mode
        // stays .p2p); a P2P attempt that still needed the
        // answer fails on its own deadline into the relay
        // fallback, which then waits for this reconnect.
        if p2p != nil {
            closeSocket()
            relayOnline = false
            devices = []
            if wantsRelay {
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard let self, self.wantsRelay, self.task == nil
                    else { return }
                    _ = await YangAPI.ensureSession()
                    guard self.wantsRelay, self.task == nil
                    else { return }
                    self.openRelay()
                }
            }
            return
        }
        let wasConnected = connected != nil || connectingName != nil
        closeSocket()
        relayOnline = false
        // The list is stale the moment the relay drops;
        // green 在线 dots on it were a lie until reconnect.
        if mode == .relay { devices = [] }
        connected = nil
        clearFrame()
        waitTimer?.cancel()
        handshakeTimer?.cancel()
        handshakeTimer = nil
        lanPhase = .idle
        resetStats()
        // A pending relay fallback keeps its connecting UI across
        // a relay reconnect; anything else returns to the list.
        if pendingFallbackId == nil {
            connectingName = nil
            connectingHint = nil
        }
        if mode == .lan {
            mode = .relay
            if wasConnected { message = "连接已断开" }
            if wantsRelay {
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self, self.wantsRelay, self.task == nil
                    else { return }
                    self.openRelay()
                }
            }
        } else if wantsRelay {
            // Relay dropped (network change): re-verify the token
            // before reconnecting.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, self.wantsRelay, self.task == nil
                else { return }
                _ = await YangAPI.ensureSession()
                guard self.wantsRelay, self.task == nil else { return }
                self.openRelay()
            }
        }
    }

    func resetTraffic() {
        totalFrameBytes = 0
        totalFrameCount = 0
    }

    private func handleFrame(_ data: Data) {
        frameCount += 1
        frameBytes += data.count
        totalFrameCount += 1
        totalFrameBytes += data.count
        let now = Date()
        if now.timeIntervalSince(statsAt) >= 1 {
            let fps = frameCount
            let kbps = frameBytes * 8 / 1000
            self.fps = fps
            fpsText = "\(fps)fps · \(kbps)kbps"
            frameCount = 0
            frameBytes = 0
            statsAt = now
            composeStats()
        }
        pendingFrameData = data
        guard !decodingFrame else { return }
        decodingFrame = true
        let epoch = frameEpoch
        Task { [weak self] in
            await self?.decodePendingFrames(epoch: epoch)
        }
    }

    private func decodePendingFrames(epoch: Int) async {
        while epoch == frameEpoch, let data = pendingFrameData {
            pendingFrameData = nil
            // Decode off the main actor, downsampled to
            // display size: frames are pushed (no pull
            // interval to tune), so decode cost is the
            // iOS-side latency. Full-res decode of a
            // 1080x2400 frame for a ~400pt-wide picture
            // wasted tens of ms per frame; 1600px long
            // edge keeps pinch zoom sharp. Latest-only
            // pending above drops stale frames instead
            // of queueing them behind the decode.
            let image = await Task.detached(
                priority: .userInteractive) {
                YangImageCache.downsample(
                    data, maxPixel: 1600)
                    ?? UIImage(data: data)
            }.value
            guard epoch == frameEpoch else { break }
            if let image {
                frame = image
                waitTimer?.cancel()
            }
        }
        decodingFrame = false
        // A clear + new session may have queued a frame while the
        // stale loop above was unwinding.
        if pendingFrameData != nil {
            decodingFrame = true
            let nextEpoch = frameEpoch
            Task { [weak self] in
                await self?.decodePendingFrames(epoch: nextEpoch)
            }
        }
    }

    private func handleText(_ text: String) {
        guard let object = (try? JSONSerialization.jsonObject(
                with: Data(text.utf8))) as? [String: Any],
              let type = object["type"] as? String else { return }
        switch type {
        case "devices":
            if !relayOnline { relayOnline = true }
            retriedAuth = false
            let raw = object["devices"] as? [[String: Any]] ?? []
            let fresh = Self.deduped(raw.compactMap { item in
                guard let id = item["device_id"] as? String,
                      YangFlavor.current == .remote
                        || (item["kind"] as? String) != "android"
                else { return nil }
                let screen = item["screen"] as? [String: Any]
                return Device(
                    id: id,
                    name: item["name"] as? String ?? "设备",
                    kind: item["kind"] as? String ?? "windows",
                    screenW: (screen?["w"] as? NSNumber)?.intValue,
                    screenH: (screen?["h"] as? NSNumber)?.intValue,
                    busy: item["busy"] as? Bool == true,
                    standby: item["standby"] as? Bool == true,
                    sameNetwork: item["same_network"] as? Bool == true)
            })
            if devices != fresh { devices = fresh }
            // A failed direct (LAN or P2P) lands here: connect
            // to the same device through the relay as soon as
            // it is listed — relay only, no second direct try.
            if let pending = pendingFallbackId,
               let match = devices.first(where: { $0.id == pending }) {
                pendingFallbackId = nil
                fallbackTimer?.cancel()
                fallbackTimer = nil
                connect(to: match, allowP2P: false)
            }
        case "p2p_answer":
            handleP2PAnswer(object)
        case "p2p_fail":
            handleP2PFail(object)
        case "connected":
            // A relay/LAN `connected` supersedes any P2P
            // attempt still hanging around.
            if mode != .p2p { teardownP2P(sendBye: true) }
            applyConnected(object)
        case "device":
            // Android LAN hello reply: ticket accepted, now ask
            // for the screen; consent happens on the phone.
            // (Windows sends `device` too; nothing to do there.)
            guard mode == .lan, lanKind == "android",
                  lanPhase == .awaitingDevice else { break }
            let raw = object["device"] as? [String: Any] ?? object
            if let deviceId = raw["device_id"] as? String,
               !deviceId.isEmpty {
                lanDeviceId = deviceId
            }
            if let name = raw["name"] as? String, !name.isEmpty {
                connectingName = name
            }
            lanPhase = .awaitingConsent
            handshakeTimer?.cancel()
            handshakeTimer = nil
            connectingHint = "连接中…"
            send(["type": "connect"])
            armWaitTimer(kind: "android")
        case "display_changed", "display", "set_display":
            applyDisplayChanged(object)
        case "error":
            let text = object["message"] as? String ?? "连接失败"
            if text == "请在 iPhone App 中验证", mode != .lan, !retriedAuth {
                // Token rejected at handshake: re-verify it with
                // the server, retry once.
                retriedAuth = true
                closeSocket()
                Task { [weak self] in
                    guard await YangAPI.verifyToken(force: true),
                          let self, self.wantsRelay, self.task == nil
                    else {
                        self?.relayOnline = false
                        self?.message = YangFlavor.current == .remote
                            ? "还没配对安卓，点「添加安卓设备」输4位码"
                            : "配对已失效，请重新配对"
                        return
                    }
                    self.openRelay()
                }
                return
            }
            // Relay errors while P2P is in play: before the
            // peer locks, the relay only carried our offer, so
            // an error means the offer path failed — fall back
            // to a relay connect, which surfaces the real
            // error if it persists. After lock (and once
            // connected over UDP) a relay error is not about
            // this session; ignore it.
            if p2p != nil {
                if p2pPhase == .stun || p2pPhase == .awaitingAnswer
                    || p2pPhase == .punching {
                    failP2P(reason: "relay_error:\(text)")
                }
                break
            }
            // Ticket rejected before `device`: relay instead.
            // An error after `connect` is a refused consent or a
            // stopped share; relaying would only re-prompt.
            if mode == .lan, lanKind == "android", connected == nil,
               lanPhase == .awaitingDevice {
                fallbackToRelay()
                return
            }
            message = text
            if connected != nil || connectingName != nil {
                // e.g. Android refused the capture consent, or
                // sharing stopped: drop back to the device list.
                connected = nil
                connectingName = nil
                connectingHint = nil
                clearFrame()
                waitTimer?.cancel()
                handshakeTimer?.cancel()
                handshakeTimer = nil
                lanPhase = .idle
                resetStats()
                if mode == .lan {
                    closeSocket()
                    mode = .relay
                    if wantsRelay { openRelay() }
                }
            }
        case "session_end":
            // Not our session while P2P carries it; UDP bye /
            // the 15s watchdog govern that teardown.
            if p2p != nil { break }
            if connected != nil || connectingName != nil {
                message = "连接已断开"
            }
            connected = nil
            connectingName = nil
            connectingHint = nil
            clearFrame()
            waitTimer?.cancel()
            handshakeTimer?.cancel()
            handshakeTimer = nil
            lanPhase = .idle
            resetStats()
            if mode == .lan {
                closeSocket()
                mode = .relay
                if wantsRelay { openRelay() }
            }
        default:
            break
        }
    }

    // MARK: - Shared connected/display handling

    /// `connected` over any transport (relay nests the device;
    /// LAN/P2P servers may send it flat). Callers set `mode`
    /// first, so the ping at the end rides the right channel.
    private func applyConnected(_ object: [String: Any]) {
        let raw = object["device"] as? [String: Any] ?? object
        let screen = raw["screen"] as? [String: Any]
        connected = Device(
            id: raw["device_id"] as? String
                ?? (mode == .lan ? lanDeviceId : p2pDevice?.id)
                ?? connectingName ?? "",
            name: raw["name"] as? String ?? p2pDevice?.name
                ?? connectingName ?? "设备",
            kind: raw["kind"] as? String
                ?? (mode == .lan ? lanKind
                    : (p2pDevice?.kind ?? "windows")),
            screenW: (screen?["w"] as? NSNumber)?.intValue
                ?? p2pDevice?.screenW,
            screenH: (screen?["h"] as? NSNumber)?.intValue
                ?? p2pDevice?.screenH,
            busy: true, standby: false,
            sameNetwork: mode == .lan)
        connectingName = nil
        connectingHint = nil
        lanPhase = .idle
        handshakeTimer?.cancel()
        handshakeTimer = nil
        frameCount = 0
        frameBytes = 0
        statsAt = Date()
        fpsText = ""
        composeStats()
        sendPingNow()
    }

    /// Controlled end switched resolution: keep the connected
    /// device's screen size current so the fitted picture and
    /// subtitle follow.
    private func applyDisplayChanged(_ object: [String: Any]) {
        let raw = object["device"] as? [String: Any] ?? object
        let screen = raw["screen"] as? [String: Any]
        let w = (screen?["w"] as? NSNumber)?.intValue
            ?? (raw["width"] as? NSNumber)?.intValue
        let h = (screen?["h"] as? NSNumber)?.intValue
            ?? (raw["height"] as? NSNumber)?.intValue
        if var current = connected, let w, let h, w > 0, h > 0 {
            current.screenW = w
            current.screenH = h
            connected = current
        }
    }

    // MARK: - P2P direct (Android)

    /// STUN (<=1.5s) -> p2p_offer over the relay socket ->
    /// p2p_answer -> hello punching every 200ms; the whole
    /// pre-lock flow has a 6s deadline. Locking the peer and
    /// sending control `connect` ends the fallback window:
    /// from there the 30s consent wait (armWaitTimer) applies,
    /// exactly like LAN, because a relay retry would only
    /// re-prompt the phone.
    private func startP2P(to device: Device) {
        connectingName = device.name
        connectingHint = "P2P直连中…"
        clearFrame()
        resetStats()
        p2pGeneration += 1
        let generation = p2pGeneration
        let sessionId = UInt32.random(in: 1...UInt32.max)
        let transport = P2PTransport(
            sessionId: sessionId,
            privateKey: P256.KeyAgreement.PrivateKey()
        ) { [weak self] packet in
            Task { @MainActor in
                self?.handleP2PPacket(packet,
                                       generation: generation)
            }
        }
        p2p = transport
        p2pDevice = device
        p2pPhase = .stun
        p2pLastPacketAt = nil
        resetP2PFrameAssembly()
        let localPort: UInt16
        do {
            localPort = try transport.start()
        } catch {
            failP2P(reason: "socket")
            return
        }
        p2pDeadlineTask?.cancel()
        p2pDeadlineTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled, let self,
                  self.p2pGeneration == generation,
                  self.p2pPhase == .stun
                    || self.p2pPhase == .awaitingAnswer
                    || self.p2pPhase == .punching
            else { return }
            self.failP2P(reason: "timeout_\(self.p2pPhase)")
        }
        Task { [weak self] in
            let srflx = await transport.stun()
            guard let self, self.p2pGeneration == generation,
                  self.p2p === transport,
                  self.p2pPhase == .stun else { return }
            var candidates: [P2PCandidate] = []
            if let ip = P2PTransport.wifiIPv4() {
                candidates.append(P2PCandidate(ip: ip,
                                               port: localPort))
            }
            if let srflx, !candidates.contains(srflx) {
                candidates.append(srflx)
            }
            YangAPI.diag(
                "p2p_stun",
                "srflx=\(srflx.map { "\($0.ip):\($0.port)" } ?? "none")"
                    + " candidates=\(candidates.count)"
                    + " local_port=\(localPort)")
            guard !candidates.isEmpty else {
                self.failP2P(reason: "no_candidates")
                return
            }
            guard self.task != nil else {
                self.failP2P(reason: "relay_down")
                return
            }
            self.p2pPhase = .awaitingAnswer
            self.send([
                "type": "p2p_offer",
                "device_id": device.id,
                "session": NSNumber(value: sessionId),
                "pubkey": transport.publicKeyData
                    .base64EncodedString(),
                "candidates": candidates.map {
                    ["ip": $0.ip, "port": Int($0.port)]
                        as [String: Any]
                },
            ])
            YangAPI.diag("p2p_offer",
                         "candidates=\(candidates.count)")
        }
    }

    private func handleP2PAnswer(_ object: [String: Any]) {
        guard let transport = p2p, p2pPhase == .awaitingAnswer,
              let session = (object["session"] as? NSNumber)?
                .uint32Value,
              session == transport.sessionId else { return }
        guard let pubkeyText = object["pubkey"] as? String,
              let pubkey = Data(base64Encoded: pubkeyText)
        else {
            failP2P(reason: "bad_pubkey")
            return
        }
        do {
            try transport.setPeerPublicKey(pubkey)
        } catch {
            failP2P(reason: "bad_pubkey")
            return
        }
        let raw = object["candidates"] as? [[String: Any]] ?? []
        var candidates: [P2PCandidate] = []
        for item in raw.prefix(8) {
            guard let ip = item["ip"] as? String,
                  Self.isIPv4(ip),
                  let port = (item["port"] as? NSNumber)?.intValue,
                  (1...65535).contains(port)
            else { continue }
            let candidate = P2PCandidate(ip: ip,
                                         port: UInt16(port))
            if !candidates.contains(candidate) {
                candidates.append(candidate)
            }
        }
        YangAPI.diag("p2p_answer",
                     "candidates=\(candidates.count)")
        guard !candidates.isEmpty else {
            failP2P(reason: "no_peer_candidates")
            return
        }
        p2pPhase = .punching
        let generation = p2pGeneration
        let hello = Self.p2pHelloPayload
        p2pHelloTask?.cancel()
        p2pHelloTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self,
                      self.p2pGeneration == generation,
                      self.p2pPhase == .punching else { return }
                transport.send(type: .hello, payload: hello,
                               to: candidates)
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }

    private func handleP2PFail(_ object: [String: Any]) {
        guard let transport = p2p else { return }
        if let session = (object["session"] as? NSNumber)?
            .uint32Value, session != transport.sessionId {
            return
        }
        let reason = (object["reason"] as? String)
            ?? (object["message"] as? String) ?? ""
        // Only the pre-lock window falls back; a late fail
        // after the peer locked must not kill a live session.
        if p2pPhase == .stun || p2pPhase == .awaitingAnswer
            || p2pPhase == .punching {
            failP2P(reason: reason.isEmpty
                    ? "p2p_fail" : "p2p_fail:\(reason)")
        } else {
            YangAPI.diag("p2p_fail_late", reason)
        }
    }

    /// Pre-lock P2P failure: one toast, then the original
    /// relay connect for the same device. The generation /
    /// phase guards in every caller make this fire once.
    private func failP2P(reason: String) {
        guard let device = p2pDevice, p2p != nil,
              p2pPhase == .stun || p2pPhase == .awaitingAnswer
                || p2pPhase == .punching
        else { return }
        YangAPI.diag("p2p_failed", reason)
        teardownP2P(sendBye: false)
        mode = .relay
        message = "P2P未通，已切换中继"
        if task != nil {
            relayConnect(to: device)
        } else {
            // Relay dropped mid-attempt: connect as soon as
            // it is back and lists the device again.
            connectingName = device.name
            connectingHint = "P2P未通，正在通过中继连接…"
            pendingFallbackId = device.id
            armPendingFallbackTimer(
                failureMessage: "P2P未通，服务器上也没找到这台设备")
            retryRelay()
        }
    }

    /// Tear the transport down and forget the attempt/session.
    /// With a locked peer, `sendBye` first sends control
    /// `disconnect` then a bye packet, best-effort. The relay
    /// socket is never touched here.
    private func teardownP2P(sendBye: Bool) {
        p2pGeneration += 1
        p2pDeadlineTask?.cancel()
        p2pDeadlineTask = nil
        p2pHelloTask?.cancel()
        p2pHelloTask = nil
        p2pWatchdogTask?.cancel()
        p2pWatchdogTask = nil
        for task in p2pPendingControls.values { task.cancel() }
        p2pPendingControls = [:]
        p2pPendingOrder = []
        p2pSeenControlSeqs = []
        p2pSeenControlOrder = []
        p2pLastPacketAt = nil
        resetP2PFrameAssembly()
        if let transport = p2p {
            if sendBye, let peer = transport.lockedPeer {
                if let payload = Self.jsonData(
                        ["type": "disconnect"]),
                   let wire = transport.encrypt(
                        type: .control, payload: payload,
                        seq: transport.nextSeq()) {
                    transport.sendRaw(wire, to: peer)
                }
                transport.send(type: .bye, payload: Data())
            }
            transport.close()
        }
        p2p = nil
        p2pDevice = nil
        p2pPhase = .idle
    }

    /// P2P session over (bye / error / 15s silence): back to
    /// the list, no automatic relay reconnect — that would
    /// re-prompt consent on the phone, same as LAN drops.
    private func endP2PSession(message text: String?) {
        teardownP2P(sendBye: false)
        mode = .relay
        connected = nil
        connectingName = nil
        connectingHint = nil
        clearFrame()
        resetStats()
        waitTimer?.cancel()
        if let text { message = text }
        if wantsRelay, task == nil { openRelay() }
    }

    private static var p2pHelloPayload: Data {
        jsonData(["role": "ios"]) ?? Data()
    }

    private static func jsonData(
        _ object: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: object)
    }

    private static func isIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".",
                               omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.count <= 3
                && part.allSatisfy { $0.isNumber }
                && (Int(part) ?? 256) <= 255
        }
    }

    private func handleP2PPacket(_ packet: P2PPacket,
                                 generation: Int) {
        guard generation == p2pGeneration,
              let transport = p2p else { return }
        switch packet.type {
        case .hello, .helloAck:
            if transport.lockedPeer == nil {
                // First authenticated packet from the peer
                // locks its address (AEAD + session id prove
                // it is the phone that answered our offer).
                guard p2pPhase == .punching else { return }
                transport.lockPeer(packet.from)
                p2pHelloTask?.cancel()
                p2pHelloTask = nil
                p2pDeadlineTask?.cancel()
                p2pDeadlineTask = nil
                p2pLastPacketAt = Date()
                YangAPI.diag(
                    "p2p_locked",
                    "peer=\(packet.from.ip):\(packet.from.port)"
                        + " via=\(packet.type == .hello ? "hello" : "hello_ack")")
                if packet.type == .hello {
                    transport.send(type: .helloAck,
                                   payload: Self.p2pHelloPayload)
                }
                p2pPhase = .awaitingConnected
                connectingHint = "连接中…"
                sendP2PControl(["type": "connect"])
                armWaitTimer(kind: "android")
            } else if packet.from == transport.lockedPeer {
                p2pLastPacketAt = Date()
                if packet.type == .hello {
                    transport.send(type: .helloAck,
                                   payload: Self.p2pHelloPayload)
                }
            }
        case .control:
            guard packet.from == transport.lockedPeer else {
                return
            }
            p2pLastPacketAt = Date()
            // Ack every copy; apply each seq once (the peer
            // resends until acked, like we do).
            var ack = Data()
            ack.appendBE(packet.seq)
            transport.send(type: .controlAck, payload: ack)
            guard !p2pSeenControlSeqs.contains(packet.seq)
            else { return }
            p2pSeenControlSeqs.insert(packet.seq)
            p2pSeenControlOrder.append(packet.seq)
            if p2pSeenControlOrder.count > 256 {
                let drop = Array(
                    p2pSeenControlOrder.prefix(128))
                p2pSeenControlOrder.removeFirst(128)
                p2pSeenControlSeqs.subtract(drop)
            }
            guard let object = (try? JSONSerialization
                    .jsonObject(with: packet.payload))
                    as? [String: Any] else { return }
            handleP2PControl(object)
        case .frame:
            guard packet.from == transport.lockedPeer else {
                return
            }
            p2pLastPacketAt = Date()
            handleP2PFrameFragment(packet)
        case .ping:
            guard packet.from == transport.lockedPeer else {
                return
            }
            p2pLastPacketAt = Date()
            transport.send(type: .pong, payload: packet.payload)
        case .pong:
            guard packet.from == transport.lockedPeer else {
                return
            }
            p2pLastPacketAt = Date()
            guard packet.payload.count == 8 else { return }
            var sentMs: UInt64 = 0
            for byte in packet.payload {
                sentMs = (sentMs << 8) | UInt64(byte)
            }
            let nowMs = UInt64(
                Date().timeIntervalSince1970 * 1000)
            guard nowMs >= sentMs, nowMs - sentMs < 10_000
            else { return }
            let rtt = Double(nowMs - sentMs)
            latencyMs = latencyMs.map { $0 * 0.7 + rtt * 0.3 }
                ?? rtt
            composeStats()
        case .bye:
            guard packet.from == transport.lockedPeer else {
                return
            }
            YangAPI.diag("p2p_disconnected", "reason=bye")
            endP2PSession(message: "连接已断开")
        case .controlAck:
            guard packet.from == transport.lockedPeer,
                  packet.payload.count >= 4 else { return }
            p2pLastPacketAt = Date()
            let acked = packet.payload.readBE32(at: 0)
            p2pPendingControls[acked]?.cancel()
            p2pPendingControls[acked] = nil
            p2pPendingOrder.removeAll { $0 == acked }
        }
    }

    /// Control JSON from the phone over UDP: same vocabulary
    /// as the relay/LAN socket.
    private func handleP2PControl(_ object: [String: Any]) {
        switch object["type"] as? String {
        case "connected":
            guard p2pPhase == .awaitingConnected else { return }
            p2pPhase = .connected
            mode = .p2p
            p2pLastPacketAt = Date()
            applyConnected(object)
            if let peer = p2p?.lockedPeer {
                YangAPI.diag(
                    "p2p_connected",
                    "peer=\(peer.ip):\(peer.port)")
            }
            startP2PWatchdog()
        case "error":
            // e.g. consent refused: back to the list, no
            // relay retry (it would only re-prompt).
            let text = object["message"] as? String ?? "连接失败"
            YangAPI.diag("p2p_disconnected",
                         "reason=error:\(text)")
            endP2PSession(message: text)
        case "session_end", "disconnect":
            YangAPI.diag("p2p_disconnected",
                         "reason=session_end")
            endP2PSession(message: "连接已断开")
        case "display_changed", "display", "set_display":
            applyDisplayChanged(object)
        default:
            break
        }
    }

    /// Reliable control: send once, resend the identical
    /// packet every 500ms until control_ack, at most 5
    /// resends. Used for `connect` and every input event.
    private func sendP2PControl(_ object: [String: Any]) {
        guard let transport = p2p,
              let peer = transport.lockedPeer,
              let payload = Self.jsonData(object) else { return }
        let seq = transport.nextSeq()
        guard let wire = transport.encrypt(
                type: .control, payload: payload, seq: seq)
        else { return }
        transport.sendRaw(wire, to: peer)
        // A burst of input must not pile up resend loops;
        // the oldest unacked control keeps its first send
        // and loses only the resends.
        while p2pPendingOrder.count >= 64 {
            let oldest = p2pPendingOrder.removeFirst()
            p2pPendingControls[oldest]?.cancel()
            p2pPendingControls[oldest] = nil
        }
        let generation = p2pGeneration
        let task = Task { [weak self] in
            for _ in 0..<5 {
                try? await Task.sleep(
                    nanoseconds: 500_000_000)
                guard !Task.isCancelled, let self,
                      self.p2pGeneration == generation,
                      self.p2pPendingControls[seq] != nil
                else { return }
                transport.sendRaw(wire, to: peer)
            }
            guard let self, self.p2pGeneration == generation
            else { return }
            self.p2pPendingControls[seq] = nil
            self.p2pPendingOrder.removeAll { $0 == seq }
        }
        p2pPendingControls[seq] = task
        p2pPendingOrder.append(seq)
    }

    private func sendP2PPing() {
        guard let transport = p2p,
              transport.lockedPeer != nil else { return }
        var payload = Data()
        payload.appendBE(UInt64(
            Date().timeIntervalSince1970 * 1000))
        transport.send(type: .ping, payload: payload)
    }

    /// 1s ping (latency + NAT keepalive) and the 15s silence
    /// rule: no packet at all for 15s means the direct path
    /// died; return to the list instead of relay-reconnecting.
    private func startP2PWatchdog() {
        p2pWatchdogTask?.cancel()
        let generation = p2pGeneration
        p2pWatchdogTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self,
                      self.p2pGeneration == generation,
                      self.p2pPhase == .connected else { return }
                self.sendP2PPing()
                if let last = self.p2pLastPacketAt,
                   Date().timeIntervalSince(last) > 15 {
                    YangAPI.diag("p2p_disconnected",
                                 "reason=no_packet_15s")
                    self.endP2PSession(message: "连接已断开")
                    return
                }
            }
        }
    }

    private func resetP2PFrameAssembly() {
        p2pFrameSeq = nil
        p2pFrameFragCount = 0
        p2pFrameFrags = [:]
        p2pFrameBytes = 0
        p2pFrameDone = false
    }

    /// Reassemble one JPEG from frame fragments. Only the
    /// newest frame seq is assembled: a newer seq discards
    /// the incomplete older frame whole, fragments of an
    /// older (or already delivered) seq are dropped.
    private func handleP2PFrameFragment(_ packet: P2PPacket) {
        guard packet.fragCount >= 1, packet.fragCount <= 1024,
              packet.fragIdx < packet.fragCount,
              !packet.payload.isEmpty else { return }
        if let current = p2pFrameSeq {
            let diff = Int32(bitPattern: packet.seq &- current)
            if diff < 0 { return }
            if diff == 0 {
                if p2pFrameDone
                    || packet.fragCount != p2pFrameFragCount {
                    return
                }
            } else {
                p2pFrameSeq = packet.seq
                p2pFrameFragCount = packet.fragCount
                p2pFrameFrags = [:]
                p2pFrameBytes = 0
                p2pFrameDone = false
            }
        } else {
            p2pFrameSeq = packet.seq
            p2pFrameFragCount = packet.fragCount
            p2pFrameFrags = [:]
            p2pFrameBytes = 0
            p2pFrameDone = false
        }
        if p2pFrameFrags[packet.fragIdx] == nil {
            p2pFrameBytes += packet.payload.count
            guard p2pFrameBytes <= 8 * 1024 * 1024 else {
                // Oversized frame: drop it, keep the seq so
                // its remaining fragments stay dropped too.
                p2pFrameFrags = [:]
                p2pFrameDone = true
                return
            }
            p2pFrameFrags[packet.fragIdx] = packet.payload
        }
        guard p2pFrameFrags.count == Int(p2pFrameFragCount)
        else { return }
        var jpeg = Data()
        jpeg.reserveCapacity(p2pFrameBytes)
        for index in 0..<p2pFrameFragCount {
            guard let fragment = p2pFrameFrags[index]
            else { return }
            jpeg.append(fragment)
        }
        p2pFrameFrags = [:]
        p2pFrameBytes = 0
        p2pFrameDone = true
        handleFrame(jpeg)
    }

    /// Android standby needs the phone's capture consent; give it
    /// 30s like the web page before giving up.
    private func armWaitTimer(kind: String) {
        waitTimer?.cancel()
        waitTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled, let self,
                  self.frame == nil,
                  self.connected != nil || self.connectingName != nil
            else { return }
            self.message = kind == "android"
                ? "连接超时，请确认安卓已开无障碍后重试" : "等待画面超时，请重试"
            self.disconnectViewer()
        }
    }
}

extension RemoteSession: URLSessionWebSocketDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        Task { @MainActor [weak self] in
            guard let self, self.task === webSocketTask else { return }
            switch self.mode {
            case .relay, .p2p:
                // .p2p: the relay socket reopened underneath
                // the UDP session; hello refreshes the list.
                self.send(["type": "hello"])
            case .lan where self.lanKind == "android":
                self.send(["type": "lan_hello",
                           "ticket": self.lanTicket ?? ""])
            case .lan:
                self.send(["type": "connect", "code": self.lanCode])
            }
        }
    }
}
