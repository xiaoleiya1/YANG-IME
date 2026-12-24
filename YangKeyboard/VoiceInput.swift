import Foundation
import AVFoundation
import Speech
import WebKit

/// 键盘内语音识别（6.3 重构）。
///
/// 已知系统限制（用户真机实测）：iOS 键盘扩展里
/// AVAudioEngine 原生录音被系统禁止，启动报
/// 2003329396，旧版因此「语音用不了」。
///
/// 新路线（与 Raycast iOS 键盘同款思路）：隐藏
/// WKWebView 里用 getUserMedia 采集麦克风，JS
/// AudioContext 把 PCM16 分片经 message handler
/// 传回原生，喂 SFSpeechRecognizer 实时识别。
/// media capture 权限在 WKUIDelegate 里放行；
/// 仍需「允许完全访问」+ 主 App 已获麦克风/语音
/// 识别授权。
///
/// 兜底链（任一环失败都不静默）：
/// 1. WebView 采集 4 秒无 PCM / JS 报错 → 明确
///    报错，语音面板给出「打开 YANG 语音」按钮；
/// 2. yang://voice 跳主 App 录音页自动录，识别
///    结果存 App Group pending，回到原 App 打开
///    YANG 键盘时自动插入上屏并清除。
///
/// 离线模型（SenseVoice/Zipformer）推理引擎
/// （sherpa-onnx 运行时）仍未接入，识别走系统
/// 语音，面板如实标注，绝不假装离线。
final class VoiceInput: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case listening
        case denied(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var transcript = ""
    /// 当前音量 0...1（波形动画用）。
    @Published private(set) var level: Double = 0
    /// 最近音量历史（波形条用，旧→新）。
    @Published private(set) var levels: [Double] =
        Array(repeating: 0, count: 24)
    /// 本次采集链路（面板如实标注）。
    @Published private(set) var captureRoute = ""

    var isListening: Bool {
        state == .listening || state == .starting
    }

    // 懒创建：键盘一出现就建识别器会拉起 Speech
    // 框架资源，普通打字用不到，推迟到真录音。
    private var recognizer: SFSpeechRecognizer? {
        if let cachedRecognizer { return cachedRecognizer }
        let made = SFSpeechRecognizer(
            locale: Locale(identifier: "zh-CN"))
        cachedRecognizer = made
        return made
    }
    private var cachedRecognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stopCompletion: ((String) -> Void)?
    /// 静音自动结束（开源听写 VAD 式）：有识别文字后
    /// 持续静音 2.4 秒、或单次最长 60 秒，回调视图
    /// 走正常完成流程（上屏/进编辑），不用再点停止。
    var onSilenceTimeout: (() -> Void)?
    private var hints: [String] = []
    private var startedAt = Date.distantPast
    private var lastSpeechAt = Date.distantPast
    private var stopTimer: Timer?
    private var startTimer: Timer?
    private var receivedPCM = false

    /// 隐藏 WebView：只在真正开始语音时才创建，
    /// 停止/取消后立即销毁。键盘扩展内存上限极低，
    /// WKWebView 常驻会让普通打字也被系统杀掉
    /// （真机闪退跳回别的输入法的主因）。
    @Published private(set) var webView: WKWebView?

    override init() { super.init() }

    private func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        config.userContentController = controller
        let view = WKWebView(frame: CGRect(x: 0, y: 0,
                                           width: 2, height: 2),
                             configuration: config)
        let proxy = WeakScriptHandler(owner: self)
        controller.add(proxy, name: "yangPCM")
        controller.add(proxy, name: "yangVoiceEvent")
        view.uiDelegate = self
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        webView = view
        view.loadHTMLString(
            Self.captureHTML,
            baseURL: URL(string: "https://yang.local/"))
        return view
    }

    private func destroyWebView() {
        guard let view = webView else { return }
        view.stopLoading()
        view.configuration.userContentController
            .removeAllScriptMessageHandlers()
        view.uiDelegate = nil
        view.removeFromSuperview()
        webView = nil
    }

    // MARK: 启动

    func start(fullAccess: Bool, hints: [String] = []) {
        guard !isListening else { return }
        // 热词提示（常用语/上下文）：喂识别器 contextual
        // strings，专名/门店话术识别更准；去重限量。
        var seen = Set<String>()
        self.hints = hints.filter {
            !$0.isEmpty && $0.count <= 16
                && seen.insert($0).inserted
        }.prefix(30).map { $0 }
        transcript = ""
        level = 0
        levels = Array(repeating: 0, count: 24)
        captureRoute = ""
        guard fullAccess else {
            state = .denied(
                "需开启「允许完全访问」，或点下面在 YANG 里录。")
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            state = .denied(
                "语音服务不可用，检查网络或在 YANG 里录。")
            return
        }
        if !recognizer.supportsOnDeviceRecognition {
            state = .denied(
                "当前设备未提供中文端上语音识别。请在系统设置中下载中文听写资源；YANG 不会转为联网识别。")
            return
        }
        // 权限申请期间也视为 starting：防止连点发起多次
        // 识别，并让取消操作能阻止迟到的授权回调启动录音。
        state = .starting
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            requestMicrophone()
        case .denied, .restricted:
            state = .denied(
                "语音识别未授权，去 YANG 里授权。")
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization {
                [weak self] status in
                DispatchQueue.main.async {
                    guard let self, self.state == .starting else { return }
                    if status == .authorized {
                        self.requestMicrophone()
                    } else {
                        self.state = .denied(
                            "语音识别未授权，去 YANG 里授权。")
                    }
                }
            }
        @unknown default:
            state = .denied("语音识别授权状态未知，请到 YANG 里重新授权。")
        }
    }

    private func requestMicrophone() {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            beginWebCapture()
        case .denied:
            state = .denied(
                "麦克风未授权，去 YANG 里授权。")
        case .undetermined:
            if #available(iOS 17.0, *) {
                AVAudioApplication
                    .requestRecordPermission { [weak self] granted in
                        DispatchQueue.main.async {
                            guard let self, self.state == .starting else { return }
                            if granted {
                                self.beginWebCapture()
                            } else {
                                self.state = .denied(
                                    "麦克风未授权，去 YANG 里授权。")
                            }
                        }
                    }
            } else {
                session.requestRecordPermission {
                    [weak self] granted in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if granted {
                            self.beginWebCapture()
                        } else {
                            self.state = .denied(
                                "麦克风未授权，去 YANG 里授权。")
                        }
                    }
                }
            }
        @unknown default:
            state = .denied("麦克风授权状态未知，请到 YANG 里重新授权。")
        }
    }

    private func beginWebCapture() {
        guard let recognizer else { return }
        teardown(cancelTask: true)
        let captureView = ensureWebView()
        receivedPCM = false
        state = .starting
        captureRoute = "键盘内采集（WebView 麦克风 → 系统语音）"

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if !hints.isEmpty {
            request.contextualStrings = hints
        }
        startedAt = Date()
        lastSpeechAt = startedAt
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }
        // 完全离线：强制系统端上识别，不保留联网降级路径。
        request.requiresOnDeviceRecognition = true
        self.request = request
        task = recognizer.recognitionTask(with: request) {
            [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription
                        .formattedString
                    // 相同 partial 不重复发布：避免视图
                    // 反复删插上屏文字（闪烁/重复）。
                    if text != self.transcript {
                        self.transcript = text
                    }
                    if result.isFinal {
                        self.finishStop()
                    }
                }
                if error != nil {
                    if self.stopCompletion != nil {
                        self.finishStop()
                    } else if self.isListening {
                        self.teardown(cancelTask: false)
                        self.state = self.transcript.isEmpty
                            ? .denied("没听清，再试一次。")
                            : .idle
                    }
                }
            }
        }

        // JS 侧开始采集；页面未就绪时 yangStart 可能
        // 还不存在，ready 事件回来后若仍在 starting
        // 会补调一次（见 handleEvent）。
        captureView.evaluateJavaScript(
            "window.yangStart && yangStart()",
            completionHandler: nil)

        // 4 秒收不到 PCM = 采集链路被系统拦下，
        // 明确报错并指到主 App 兜底，不假装在听。
        startTimer?.invalidate()
        startTimer = Timer.scheduledTimer(
            withTimeInterval: 4, repeats: false) {
            [weak self] _ in
            guard let self, self.state == .starting,
                  !self.receivedPCM else { return }
            self.teardown(cancelTask: true)
            self.state = .denied(
                "键盘内没采到声音，点下面在 YANG 里录。")
        }
    }

    // MARK: PCM 接收（JS → 原生）

    fileprivate func handlePCM(base64: String,
                               sampleRate: Double,
                               level rawLevel: Double) {
        guard isListening else { return }
        if !receivedPCM {
            receivedPCM = true
            startTimer?.invalidate()
            startTimer = nil
            if state == .starting { state = .listening }
        }
        let clamped = min(max(rawLevel, 0), 1)
        // 音量平滑：波形不抖，静音判定更稳。
        level = level * 0.55 + clamped * 0.45
        levels.removeFirst()
        levels.append(level)
        let now = Date()
        if clamped > 0.10 { lastSpeechAt = now }
        let silentTooLong = state == .listening
            && !transcript.isEmpty
            && now.timeIntervalSince(lastSpeechAt) > 2.4
        let tooLong = state == .listening
            && now.timeIntervalSince(startedAt) > 60
        if silentTooLong || tooLong {
            if let timeout = onSilenceTimeout {
                onSilenceTimeout = nil
                timeout()
            }
        }

        let rate = sampleRate > 0 ? sampleRate : 48000
        guard let data = Data(base64Encoded: base64),
              data.count >= 2,
              let format = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: rate,
                channels: 1, interleaved: true)
        else { return }
        let frameCount = AVAudioFrameCount(data.count / 2)
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: format, frameCapacity: frameCount)
        else { return }
        buffer.frameLength = frameCount
        if let channel = buffer.int16ChannelData?[0] {
            data.withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    memcpy(channel, base, data.count)
                }
            }
        }
        request?.append(buffer)
    }

    fileprivate func handleEvent(_ name: String,
                                 detail: String) {
        switch name {
        case "ready":
            if state == .starting {
                webView?.evaluateJavaScript(
                    "window.yangStart && yangStart()",
                    completionHandler: nil)
            }
        case "error":
            guard isListening else { return }
            teardown(cancelTask: true)
            state = .denied(
                "键盘内麦克风启动失败（\(detail)）。点下面「打开 YANG 语音」在主 App 里录，回来自动上屏。")
        default:
            break
        }
    }

    // MARK: 停止 / 取消

    /// 停止并等最终结果，然后回调文字供上屏。
    func stop(completion: @escaping (String) -> Void) {
        // 防重复上屏：完成流程进行中连点停止/上屏，
        // 后续调用直接忽略，不再回调第二份文字。
        guard stopCompletion == nil else { return }
        onSilenceTimeout = nil
        guard isListening else {
            completion(transcript)
            return
        }
        stopCompletion = completion
        state = .idle
        startTimer?.invalidate()
        startTimer = nil
        webView?.evaluateJavaScript(
            "window.yangStop && yangStop()",
            completionHandler: nil)
        request?.endAudio()
        task?.finish()
        stopTimer?.invalidate()
        stopTimer = Timer.scheduledTimer(
            withTimeInterval: 1.5, repeats: false) {
            [weak self] _ in
            self?.finishStop()
        }
    }

    /// 外部提示（没听清等）：说人话，不静默失败，
    /// 已识别草稿 transcript 保留不清。
    func showNotice(_ message: String) {
        if !isListening { state = .denied(message) }
    }

    /// 清空已识别文字重说（识别继续）。
    func clearTranscript() { transcript = "" }

    /// 直接取消（切面板/键盘消失），不上屏。
    func cancel() {
        onSilenceTimeout = nil
        stopTimer?.invalidate()
        stopTimer = nil
        startTimer?.invalidate()
        startTimer = nil
        stopCompletion = nil
        teardown(cancelTask: true)
        if isListening { state = .idle }
        level = 0
    }

    private func finishStop() {
        stopTimer?.invalidate()
        stopTimer = nil
        let completion = stopCompletion
        stopCompletion = nil
        let text = transcript
        teardown(cancelTask: false)
        if isListening { state = .idle }
        level = 0
        completion?(text)
    }

    private func teardown(cancelTask: Bool) {
        webView?.evaluateJavaScript(
            "window.yangStop && yangStop()",
            completionHandler: nil)
        request?.endAudio()
        request = nil
        if cancelTask { task?.cancel() }
        task = nil
        // 用完即销毁 WebView，把内存还给打字。
        destroyWebView()
    }

    // MARK: 采集页（getUserMedia → PCM16 分片）

    private static let captureHTML = """
    <!doctype html><html><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width">
    </head><body><script>
    var stream = null, ctx = null, node = null, src = null;
    function post(name, body) {
      try { window.webkit.messageHandlers[name].postMessage(body); }
      catch (e) {}
    }
    function b64(bytes) {
      var s = '', chunk = 0x8000;
      for (var i = 0; i < bytes.length; i += chunk) {
        s += String.fromCharCode.apply(null,
          bytes.subarray(i, i + chunk));
      }
      return btoa(s);
    }
    window.yangStart = function() {
      if (stream) { return; }
      if (!navigator.mediaDevices ||
          !navigator.mediaDevices.getUserMedia) {
        post('yangVoiceEvent',
             {name: 'error', detail: 'getUserMedia 不可用'});
        return;
      }
      navigator.mediaDevices.getUserMedia({audio: {
        echoCancellation: true, noiseSuppression: true,
        autoGainControl: true
      }}).then(function(s) {
        stream = s;
        ctx = new (window.AudioContext ||
                   window.webkitAudioContext)();
        src = ctx.createMediaStreamSource(s);
        node = ctx.createScriptProcessor(4096, 1, 1);
        node.onaudioprocess = function(ev) {
          var input = ev.inputBuffer.getChannelData(0);
          var pcm = new Int16Array(input.length);
          var sum = 0;
          for (var i = 0; i < input.length; i++) {
            var v = Math.max(-1, Math.min(1, input[i]));
            pcm[i] = v < 0 ? v * 0x8000 : v * 0x7FFF;
            sum += v * v;
          }
          var rms = Math.sqrt(sum / input.length);
          post('yangPCM', {
            b64: b64(new Uint8Array(pcm.buffer)),
            rate: ctx.sampleRate,
            level: Math.min(1, rms * 4)
          });
        };
        src.connect(node);
        node.connect(ctx.destination);
        if (ctx.state === 'suspended') { ctx.resume(); }
      }).catch(function(err) {
        post('yangVoiceEvent', {name: 'error',
          detail: (err && err.name) ? err.name : '采集被拒'});
      });
    };
    window.yangStop = function() {
      try { if (node) { node.disconnect(); } } catch (e) {}
      try { if (src) { src.disconnect(); } } catch (e) {}
      try { if (ctx) { ctx.close(); } } catch (e) {}
      if (stream) {
        stream.getTracks().forEach(function(t) { t.stop(); });
      }
      stream = null; ctx = null; node = null; src = null;
    };
    post('yangVoiceEvent', {name: 'ready', detail: ''});
    </script></body></html>
    """
}

/// WKUserContentController 强引用 handler，用弱代理
/// 断环（handler → VoiceInput → webView → controller）。
private final class WeakScriptHandler: NSObject,
    WKScriptMessageHandler {
    weak var owner: VoiceInput?
    init(owner: VoiceInput) { self.owner = owner }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let owner,
              let body = message.body as? [String: Any]
        else { return }
        if message.name == "yangPCM" {
            owner.handlePCM(
                base64: body["b64"] as? String ?? "",
                sampleRate: (body["rate"] as? NSNumber)?
                    .doubleValue ?? 48000,
                level: (body["level"] as? NSNumber)?
                    .doubleValue ?? 0)
        } else if message.name == "yangVoiceEvent" {
            owner.handleEvent(
                body["name"] as? String ?? "",
                detail: body["detail"] as? String ?? "")
        }
    }
}

extension VoiceInput: WKUIDelegate {
    /// 放行 WebView 内的麦克风采集请求（iOS 15+）。
    /// 是否真能采到由系统 + 完全访问决定，采不到
    /// 走 4 秒超时报错 + 主 App 兜底，不假装成功。
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.grant)
    }
}
