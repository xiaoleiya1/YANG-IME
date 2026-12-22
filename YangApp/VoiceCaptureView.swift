import SwiftUI
import AVFoundation
import Speech
import UIKit

/// 主 App 语音录音页（yang://voice 直达）。
///
/// 键盘扩展内录音受系统限制时（原生录音被禁、
/// WebView 采集也可能被拦），这是兜底链路：
/// 打开即自动开始录音 → 实时转文字 → 点「完成」
/// 存入 App Group pending → 回到刚才的 App 打开
/// YANG 键盘，自动插入上屏并清除（需完全访问）。
///
/// 识别走系统语音；离线模型推理引擎仍未接入，
/// 页面如实标注，不假装离线。
struct VoiceCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = VoiceRecorder()
    @State private var saved = false
    @State private var saveHint = ""
    @State private var copied = false

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("语音输入")
                    .font(.title3.weight(.bold))
                Spacer()
                Button("关闭") {
                    recorder.cancel()
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
            }

            waveform
                .frame(height: 64)

            Text(statusText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(recorder.isRecording
                                 ? Color.red : Color.secondary)
                .multilineTextAlignment(.center)

            ScrollView {
                Text(recorder.transcript.isEmpty
                     ? "说的话会实时显示在这里…"
                     : recorder.transcript)
                    .font(.title3)
                    .foregroundStyle(recorder.transcript.isEmpty
                                     ? Color.secondary
                                     : Color.primary)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
                    .padding(16)
            }
            .frame(minHeight: 120)
            .background(Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 18,
                                             style: .continuous))

            if let error = recorder.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Color.red)
                    .multilineTextAlignment(.center)
            }

            if !saveHint.isEmpty {
                Text(saveHint)
                    .font(.footnote)
                    .foregroundStyle(Color.orange)
                    .multilineTextAlignment(.center)
            }

            if saved {
                Label("已保存。切回刚才的 App，打开 YANG 键盘就会自动上屏（需已开「允许完全访问」）。",
                      systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.green)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 12) {
                Button {
                    saved = false
                    saveHint = ""
                    if recorder.isRecording {
                        recorder.stop()
                    } else {
                        recorder.start()
                    }
                } label: {
                    Label(recorder.isRecording ? "停止" : "开始录音",
                          systemImage: recorder.isRecording
                              ? "stop.fill" : "mic.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                }
                .buttonStyle(.bordered)
                .tint(recorder.isRecording ? .red : .green)

                Button {
                    recorder.stop { text in
                        let clean = text.trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else {
                            saved = false
                            saveHint = "还没识别到文字，请说完再完成。"
                            return
                        }
                        VoicePending.save(clean)
                        saved = true
                        saveHint = ""
                    }
                } label: {
                    Label("完成，回去上屏",
                          systemImage: "paperplane.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(recorder.transcript.isEmpty
                          && !recorder.isRecording)
            }

            Button(copied ? "已复制" : "复制这段话") {
                UIPasteboard.general.string = recorder.transcript
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    copied = false
                }
            }
            .font(.footnote.weight(.semibold))
            .disabled(recorder.transcript.isEmpty)

            Text("完全离线：使用系统端上语音识别，不接入在线语言模型。设备未安装中文端上识别资源时会明确提示，不会转联网。")
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)

            Spacer(minLength: 0)
        }
        .padding(20)
        .onAppear { recorder.start() }
        .onDisappear { recorder.cancel() }
    }

    private var statusText: String {
        if recorder.isRecording {
            return "正在听…说完点「完成，回去上屏」"
        }
        if saved { return "录好了" }
        return recorder.transcript.isEmpty
            ? "点「开始录音」说话" : "已停止，可继续录或完成上屏"
    }

    private var waveform: some View {
        HStack(spacing: 3) {
            ForEach(Array(recorder.levels.enumerated()),
                    id: \.offset) { item in
                Capsule()
                    .fill(recorder.isRecording
                          ? Color.green : Color.secondary.opacity(0.35))
                    .frame(width: 4,
                           height: max(4, item.element * 60))
            }
        }
        .animation(.easeOut(duration: 0.08),
                   value: recorder.levels)
    }
}

/// 主 App 录音器：AVAudioEngine 在主 App 里可用
/// （被禁的只是键盘扩展），tap 缓冲喂系统识别。
final class VoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var transcript = ""
    @Published private(set) var levels: [Double] =
        Array(repeating: 0, count: 28)
    @Published private(set) var errorMessage: String?

    private let recognizer = SFSpeechRecognizer(
        locale: Locale(identifier: "zh-CN"))
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stopCompletion: ((String) -> Void)?
    private var stopTimer: Timer?

    func start() {
        guard !isRecording else { return }
        errorMessage = nil
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "系统端上语音识别不可用；YANG 不会转为联网识别。"
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            errorMessage = "当前设备未安装中文端上识别资源，请在系统设置中下载中文听写资源后重试。"
            return
        }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            requestMicrophone()
        case .denied, .restricted:
            errorMessage = "语音识别已被拒绝：系统设置 → YANG → 打开「语音识别」。"
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization {
                [weak self] status in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if status == .authorized {
                        self.requestMicrophone()
                    } else {
                        self.errorMessage =
                            "语音识别未授权：系统设置 → YANG → 打开「语音识别」后重试。"
                    }
                }
            }
        @unknown default:
            errorMessage = "语音识别授权状态未知。"
        }
    }

    private func requestMicrophone() {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            beginRecording()
        case .denied:
            errorMessage = "麦克风已被拒绝：系统设置 → YANG → 打开「麦克风」。"
        case .undetermined:
            if #available(iOS 17.0, *) {
                AVAudioApplication
                    .requestRecordPermission { [weak self] granted in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            if granted {
                                self.beginRecording()
                            } else {
                                self.errorMessage =
                                    "麦克风未授权：系统设置 → YANG → 打开「麦克风」后重试。"
                            }
                        }
                    }
            } else {
                session.requestRecordPermission {
                    [weak self] granted in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if granted {
                            self.beginRecording()
                        } else {
                            self.errorMessage =
                                "麦克风未授权：系统设置 → YANG → 打开「麦克风」后重试。"
                        }
                    }
                }
            }
        @unknown default:
            errorMessage = "麦克风授权状态未知。"
        }
    }

    private func beginRecording() {
        guard let recognizer else { return }
        teardown(cancelTask: true)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default,
                                    options: .duckOthers)
            try session.setActive(
                true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "录音启动失败，请检查麦克风权限后重试"
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }
        request.requiresOnDeviceRecognition = true
        self.request = request
        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0
        else {
            errorMessage = "麦克风无输入，请检查授权后重试。"
            teardown(cancelTask: true)
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024,
                         format: format) { [weak self] buffer, _ in
            self?.request?.append(buffer)
            // RMS 音量 → 波形。
            guard let channel = buffer.floatChannelData?[0]
            else { return }
            let frames = Int(buffer.frameLength)
            guard frames > 0 else { return }
            var sum: Float = 0
            for i in 0..<frames {
                sum += channel[i] * channel[i]
            }
            let rms = sqrt(sum / Float(frames))
            let level = min(1, Double(rms) * 5)
            DispatchQueue.main.async {
                guard let self, self.isRecording else { return }
                self.levels.removeFirst()
                self.levels.append(level)
            }
        }
        task = recognizer.recognitionTask(with: request) {
            [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let result {
                    self.transcript = result.bestTranscription
                        .formattedString
                    if result.isFinal { self.finishStop() }
                }
                if error != nil {
                    if self.stopCompletion != nil {
                        self.finishStop()
                    } else if self.isRecording {
                        self.teardown(cancelTask: false)
                        self.isRecording = false
                        if self.transcript.isEmpty {
                            self.errorMessage =
                                "识别中断，没听清，再试一次。"
                        }
                    }
                }
            }
        }
        engine.prepare()
        do {
            try engine.start()
            isRecording = true
        } catch {
            errorMessage = "录音启动失败，请检查麦克风权限后重试"
            teardown(cancelTask: true)
        }
    }

    func stop(completion: ((String) -> Void)? = nil) {
        guard isRecording else {
            completion?(transcript)
            return
        }
        stopCompletion = completion
        isRecording = false
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        request?.endAudio()
        task?.finish()
        stopTimer?.invalidate()
        stopTimer = Timer.scheduledTimer(
            withTimeInterval: 1.5, repeats: false) {
            [weak self] _ in
            self?.finishStop()
        }
    }

    func cancel() {
        stopTimer?.invalidate()
        stopTimer = nil
        stopCompletion = nil
        teardown(cancelTask: true)
        isRecording = false
    }

    private func finishStop() {
        stopTimer?.invalidate()
        stopTimer = nil
        let completion = stopCompletion
        stopCompletion = nil
        let text = transcript
        teardown(cancelTask: false)
        isRecording = false
        completion?(text)
    }

    private func teardown(cancelTask: Bool) {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        request?.endAudio()
        request = nil
        if cancelTask { task?.cancel() }
        task = nil
        try? AVAudioSession.sharedInstance()
            .setActive(false,
                       options: .notifyOthersOnDeactivation)
    }
}
