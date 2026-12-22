import Foundation
import SwiftUI
import CryptoKit

/// 离线语音模型（按需下载，不进安装包）。
///
/// 选型（2026-12-19 核实，sherpa-onnx 官方模型）：
/// - SenseVoiceSmall INT8：准确率最高，中英日韩粤，
///   model.int8.onnx 239,233,841 B + tokens.txt，
///   非流式（说完出字，带标点 ITN）。
/// - Zipformer Small CTC 中文 INT8：流式边说边出字，
///   model.int8.onnx 约 26.3 MB + tokens/bbpe，极速省空间，
///   准确率低于 SenseVoice。
/// 两者二选一下载即可，也可都下、随时切换/删除。
///
/// 下载源：Hugging Face 上 sherpa-onnx 作者 csukuangfj 的
/// 仓库，固定 revision 逐文件下载（不用 tar.bz2，免解压
/// 依赖）。SenseVoice 两文件有官方 LFS SHA-256，下载后
/// 强制校验；Zipformer 上游未公布逐文件哈希，首次下载
/// 记录大小+SHA-256 到清单（manifest.json），之后每次
/// 校验都与清单比对，文件被改/损坏能查出来。
///
/// 存储：App Group 共享容器 VoiceModels/<id>/，主 App
/// 下载、键盘扩展读取（需「允许完全访问」）。不备份
/// （isExcludedFromBackup），删模型即释放空间。
///
/// 推理引擎：模型文件本身不等于能识别，还需链接
/// sherpa-onnx 运行时（xcframework）。引擎接入点只有
/// `OfflineVoiceEngine` 一处；未接入前 `isRuntimeLinked`
/// 为 false，语音入口如实提示并走系统语音兜底，
/// 绝不假装离线识别。接入时把运行时加进 YangKeyboard
/// target 并在此实现流式/非流式两条解码路径即可，
/// 下载/校验/选择层不用改。

enum VoiceModelID: String, CaseIterable, Identifiable {
    case senseVoice = "sensevoice"
    case zipformer = "zipformer"
    var id: String { rawValue }
}

struct VoiceModelFileSpec {
    var name: String
    var url: URL
    /// 精确字节数；0 = 上游只给了约数，以清单记录为准。
    var exactBytes: Int64
    /// 官方 SHA-256（小写 hex）；nil = 首次下载记录。
    var sha256: String?
    /// 合理性下限，防下载到错误页/截断文件还当成功。
    var minBytes: Int64
}

struct VoiceModelSpec: Identifiable {
    var id: VoiceModelID
    var title: String
    var tagline: String
    var detail: String
    var approxBytes: Int64
    var files: [VoiceModelFileSpec]

    static let senseVoice = VoiceModelSpec(
        id: .senseVoice,
        title: "SenseVoice 高质量",
        tagline: "约 230 MB · 准确率最高",
        detail: "中英日韩粤 · 说完出字带标点 · 适合长句和门店话术",
        approxBytes: 239_549_735,
        files: [
            VoiceModelFileSpec(
                name: "model.int8.onnx",
                url: URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/2365baeacb507f821a0c8120fcee3d484dba7a07/model.int8.onnx")!,
                exactBytes: 239_233_841,
                sha256: "c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51",
                minBytes: 200_000_000),
            VoiceModelFileSpec(
                name: "tokens.txt",
                url: URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/2365baeacb507f821a0c8120fcee3d484dba7a07/tokens.txt")!,
                exactBytes: 315_894,
                sha256: "f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc",
                minBytes: 100_000),
        ])

    static let zipformer = VoiceModelSpec(
        id: .zipformer,
        title: "Zipformer 极速",
        tagline: "约 27 MB · 流式边说边出字",
        detail: "纯中文 · 占用小、反应快 · 适合短句和空间紧张时",
        approxBytes: 26_800_000,
        files: [
            VoiceModelFileSpec(
                name: "model.int8.onnx",
                url: URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01/resolve/a5f60fe00dcfbaf68fcc1c6b5cf53061e144d6da/model.int8.onnx")!,
                exactBytes: 0,
                sha256: nil,
                minBytes: 20_000_000),
            VoiceModelFileSpec(
                name: "tokens.txt",
                url: URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01/resolve/a5f60fe00dcfbaf68fcc1c6b5cf53061e144d6da/tokens.txt")!,
                exactBytes: 0,
                sha256: nil,
                minBytes: 5_000),
            VoiceModelFileSpec(
                name: "bbpe.model",
                url: URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01/resolve/a5f60fe00dcfbaf68fcc1c6b5cf53061e144d6da/bbpe.model")!,
                exactBytes: 0,
                sha256: nil,
                minBytes: 100_000),
        ])

    static let all: [VoiceModelSpec] = [.senseVoice, .zipformer]

    static func spec(_ id: VoiceModelID) -> VoiceModelSpec {
        all.first { $0.id == id } ?? .zipformer
    }
}

/// sherpa-onnx 推理运行时接入点（唯一一处）。
/// 链接运行时后改 true 并实现解码；此前语音走系统兜底。
enum OfflineVoiceEngine {
    static let isRuntimeLinked = false
}

/// 主 App 语音兜底的待上屏文本（App Group 共享）：
/// yang://voice 在主 App 录音识别后存这里，回到
/// 原 App 打开 YANG 键盘时自动插入并清除。
/// 键盘侧读取需「允许完全访问」；无完全访问时
/// 读不到，语音面板会如实提示。
enum VoicePending {
    static let textKey = "yang-kb-pending-voice"
    static let timeKey = "yang-kb-pending-voice-at"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: VoiceModelStore.appGroup)
            ?? .standard
    }

    static func save(_ text: String) {
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        defaults.set(trimmed, forKey: textKey)
        defaults.set(Date().timeIntervalSince1970,
                     forKey: timeKey)
    }

    /// 取出并清除（只上屏一次）；超过 10 分钟的
    /// 旧文本直接丢弃，避免隔天突然插入。
    static func consume() -> String? {
        let text = defaults.string(forKey: textKey)
        let at = defaults.double(forKey: timeKey)
        defaults.removeObject(forKey: textKey)
        defaults.removeObject(forKey: timeKey)
        guard let text, !text.isEmpty,
              Date().timeIntervalSince1970 - at < 600
        else { return nil }
        return text
    }
}

enum VoiceModelState: Equatable {
    case notDownloaded
    case downloading(Double)
    case verifying
    case ready
    case failed(String)
}

private struct VoiceModelManifest: Codable {
    struct Entry: Codable {
        var bytes: Int64
        var sha256: String
    }
    var modelID: String
    var files: [String: Entry]
    var downloadedAt: String
}

final class VoiceModelStore: ObservableObject {
    static let shared = VoiceModelStore()
    static let appGroup = "group.com.yang.workbench"
    private static let selectedKey = "yang-voice-model"

    @Published private(set) var states:
        [VoiceModelID: VoiceModelState] = [:]
    @Published private(set) var selectedID: VoiceModelID
    @Published private(set) var message = ""

    private let defaults: UserDefaults
    private var downloadTasks: [VoiceModelID: Task<Void, Never>] = [:]
    private var delegates: [VoiceModelID: ModelDownloadDelegate] = [:]

    private init() {
        defaults = UserDefaults(suiteName: Self.appGroup) ?? .standard
        // 默认推荐 Zipformer 极速：小、快、边说边出字。
        selectedID = VoiceModelID(
            rawValue: defaults.string(forKey: Self.selectedKey) ?? "")
            ?? .zipformer
        refresh()
    }

    // MARK: - 路径与存储

    /// App Group 共享容器（主 App 写、键盘读）；
    /// 拿不到时退回本进程 Application Support
    /// （键盘无完全访问时会走到这里，模型显示未下载）。
    var rootURL: URL {
        if let group = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier:
                            Self.appGroup) {
            return group.appendingPathComponent(
                "VoiceModels", isDirectory: true)
        }
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent(
            "VoiceModels", isDirectory: true)
    }

    func directory(for id: VoiceModelID) -> URL {
        rootURL.appendingPathComponent(id.rawValue,
                                       isDirectory: true)
    }

    func fileURL(_ id: VoiceModelID, _ name: String) -> URL {
        directory(for: id).appendingPathComponent(name)
    }

    private func manifestURL(_ id: VoiceModelID) -> URL {
        directory(for: id).appendingPathComponent("manifest.json")
    }

    func usedBytes(_ id: VoiceModelID) -> Int64 {
        VoiceModelSpec.spec(id).files.reduce(0) { sum, file in
            sum + fileSize(fileURL(id, file.name))
        }
    }

    func freeBytes() -> Int64 {
        let values = try? rootURL.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage {
            return free
        }
        let attrs = try? FileManager.default.attributesOfFileSystem(
            forPath: NSHomeDirectory())
        return (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }

    private func fileSize(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default
            .attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes,
                                  countStyle: .file)
    }

    // MARK: - 状态与快速校验（不哈希，启动/进页用）

    func state(_ id: VoiceModelID) -> VoiceModelState {
        states[id] ?? .notDownloaded
    }

    func isReady(_ id: VoiceModelID) -> Bool {
        state(id) == .ready
    }

    /// 文件齐全 + 大小与清单/官方值一致才算就绪；
    /// 半成品（.part、缺文件、大小不对）一律未下载。
    func quickCheck(_ id: VoiceModelID) -> Bool {
        let spec = VoiceModelSpec.spec(id)
        guard let manifest = loadManifest(id) else { return false }
        for file in spec.files {
            let size = fileSize(fileURL(id, file.name))
            guard size >= file.minBytes,
                  let entry = manifest.files[file.name],
                  entry.bytes == size else { return false }
            if file.exactBytes > 0, size != file.exactBytes {
                return false
            }
        }
        return true
    }

    func refresh() {
        for spec in VoiceModelSpec.all {
            if case .downloading = state(spec.id) { continue }
            if case .verifying = state(spec.id) { continue }
            states[spec.id] = quickCheck(spec.id)
                ? .ready : .notDownloaded
        }
        // 已下好的模型自动生效，不用再手动选。
        if !isReady(selectedID),
           let ready = VoiceModelSpec.all.first(
               where: { isReady($0.id) }) {
            selectedID = ready.id
            defaults.set(ready.id.rawValue,
                         forKey: Self.selectedKey)
        }
    }

    private func loadManifest(_ id: VoiceModelID)
        -> VoiceModelManifest? {
        guard let data = try? Data(contentsOf: manifestURL(id))
        else { return nil }
        return try? JSONDecoder().decode(
            VoiceModelManifest.self, from: data)
    }

    // MARK: - 选择（二选一，未就绪则系统兜底）

    func select(_ id: VoiceModelID) {
        selectedID = id
        defaults.set(id.rawValue, forKey: Self.selectedKey)
        message = isReady(id)
            ? "已切换到\(VoiceModelSpec.spec(id).title)"
            : "已选\(VoiceModelSpec.spec(id).title)，下载完成后生效；现在用系统语音"
    }

    /// 语音入口当前实际走哪条路，如实给用户看。
    var engineDescription: String {
        let spec = VoiceModelSpec.spec(selectedID)
        if isReady(selectedID) {
            return OfflineVoiceEngine.isRuntimeLinked
                ? "离线语音 · \(spec.title)"
                : "\(spec.title)模型已就绪 · 推理引擎待接入，暂用系统语音"
        }
        return "未下载离线模型 · 系统语音兜底"
    }

    // MARK: - 下载（逐文件、进度、可取消、原子落盘）

    func download(_ id: VoiceModelID) {
        if case .downloading = state(id) { return }
        let spec = VoiceModelSpec.spec(id)
        // 存储校验：留 15% + 50 MB 余量，不够不开始，
        // 免得下到一半把手机塞满。
        let needed = Int64(Double(spec.approxBytes) * 1.15)
            + 50_000_000
        let free = freeBytes()
        guard free > needed else {
            let reason = "空间不足：需要约\(Self.formatBytes(needed))，可用\(Self.formatBytes(free))"
            states[id] = .failed(reason)
            message = reason
            return
        }
        states[id] = .downloading(0)
        message = "正在下载\(spec.title)，建议连 Wi-Fi"
        downloadTasks[id] = Task { [weak self] in
            await self?.performDownload(id)
        }
    }

    func cancelDownload(_ id: VoiceModelID) {
        delegates[id]?.cancel()
        downloadTasks[id]?.cancel()
        downloadTasks[id] = nil
        states[id] = quickCheck(id) ? .ready : .notDownloaded
        message = "已取消下载"
    }

    private func performDownload(_ id: VoiceModelID) async {
        let spec = VoiceModelSpec.spec(id)
        let dir = directory(for: id)
        do {
            try FileManager.default.createDirectory(
                at: dir, withIntermediateDirectories: true)
            excludeFromBackup(rootURL)
            var entries: [String: VoiceModelManifest.Entry] = [:]
            var doneBytes: Int64 = 0
            for file in spec.files {
                let part = dir.appendingPathComponent(
                    file.name + ".part")
                try? FileManager.default.removeItem(at: part)
                let delegate = ModelDownloadDelegate(
                    destination: part)
                delegates[id] = delegate
                let base = doneBytes
                delegate.onProgress = { [weak self] written in
                    DispatchQueue.main.async {
                        guard let self,
                              case .downloading = self.state(id)
                        else { return }
                        let total = max(spec.approxBytes, 1)
                        self.states[id] = .downloading(
                            min(0.99, Double(base + written)
                                / Double(total)))
                    }
                }
                try await delegate.start(url: file.url)
                delegates[id] = nil
                // 存储校验：大小下限/精确值 + SHA-256。
                await MainActor.run { states[id] = .verifying }
                let size = fileSize(part)
                guard size >= file.minBytes else {
                    throw VoiceModelError.badFile(
                        "\(file.name) 大小异常（\(Self.formatBytes(size))），已丢弃，请重试")
                }
                if file.exactBytes > 0, size != file.exactBytes {
                    throw VoiceModelError.badFile(
                        "\(file.name) 大小与官方不一致，已丢弃，请重试")
                }
                let hash = try await Task.detached(
                    priority: .utility) {
                    try Self.sha256(of: part)
                }.value
                if let expected = file.sha256, hash != expected {
                    throw VoiceModelError.badFile(
                        "\(file.name) 校验失败（SHA-256 不符），已丢弃，请重试")
                }
                let dest = fileURL(id, file.name)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: part, to: dest)
                entries[file.name] = .init(bytes: size,
                                           sha256: hash)
                doneBytes += size
            }
            let manifest = VoiceModelManifest(
                modelID: id.rawValue, files: entries,
                downloadedAt: ISO8601DateFormatter()
                    .string(from: Date()))
            let data = try JSONEncoder().encode(manifest)
            try data.write(to: manifestURL(id),
                           options: .atomic)
            await MainActor.run {
                states[id] = .ready
                downloadTasks[id] = nil
                select(id)
                message = "\(spec.title)下载完成并校验通过"
            }
        } catch is CancellationError {
            cleanupParts(id)
            await MainActor.run {
                states[id] = quickCheck(id)
                    ? .ready : .notDownloaded
                downloadTasks[id] = nil
            }
        } catch {
            cleanupParts(id)
            let reason = (error as? VoiceModelError)?.message
                ?? "下载失败：\(error.localizedDescription)"
            await MainActor.run {
                states[id] = .failed(reason)
                message = reason
                downloadTasks[id] = nil
            }
        }
    }

    private func cleanupParts(_ id: VoiceModelID) {
        for file in VoiceModelSpec.spec(id).files {
            try? FileManager.default.removeItem(
                at: directory(for: id).appendingPathComponent(
                    file.name + ".part"))
        }
    }

    private func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    // MARK: - 完整校验 / 删除

    /// 重新哈希全部文件，与官方值/清单比对。
    func verify(_ id: VoiceModelID) {
        if case .downloading = state(id) { return }
        if case .verifying = state(id) { return }
        states[id] = .verifying
        message = "正在校验\(VoiceModelSpec.spec(id).title)…"
        // Detached: hashing up to 230MB on the main actor
        // froze the whole page until it finished.
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let result = self.fullVerify(id)
            await MainActor.run {
                switch result {
                case .success:
                    self.states[id] = .ready
                    self.message =
                        "\(VoiceModelSpec.spec(id).title)校验通过"
                case .failure(let error):
                    self.states[id] = .failed(error.message)
                    self.message = error.message
                }
            }
        }
    }

    private func fullVerify(_ id: VoiceModelID)
        -> Result<Void, VoiceModelError> {
        guard let manifest = loadManifest(id) else {
            return .failure(.badFile("没有下载清单，请重新下载"))
        }
        for file in VoiceModelSpec.spec(id).files {
            let url = fileURL(id, file.name)
            let size = fileSize(url)
            guard let entry = manifest.files[file.name],
                  size == entry.bytes, size >= file.minBytes
            else {
                return .failure(.badFile(
                    "\(file.name) 缺失或大小不对，请重新下载"))
            }
            guard let hash = try? Self.sha256(of: url),
                  hash == entry.sha256,
                  file.sha256 == nil || hash == file.sha256
            else {
                return .failure(.badFile(
                    "\(file.name) 已损坏（SHA-256 不符），请删除后重新下载"))
            }
        }
        return .success(())
    }

    func delete(_ id: VoiceModelID) {
        cancelDownload(id)
        try? FileManager.default.removeItem(
            at: directory(for: id))
        states[id] = .notDownloaded
        message = "已删除\(VoiceModelSpec.spec(id).title)，空间已释放"
    }

    /// 分块哈希，239 MB 文件不整块进内存。
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize()
            .map { String(format: "%02x", $0) }.joined()
    }
}

enum VoiceModelError: Error {
    case badFile(String)
    var message: String {
        switch self {
        case .badFile(let text): return text
        }
    }
}

/// 单文件下载：进度回调 + 落到 .part 临时文件，
/// 校验通过才由 Store 原子改名，半成品永不冒充模型。
private final class ModelDownloadDelegate: NSObject,
    URLSessionDownloadDelegate {
    private let destination: URL
    var onProgress: ((Int64) -> Void)?
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var finished = false

    init(destination: URL) {
        self.destination = destination
    }

    func start(url: URL) async throws {
        try await withCheckedThrowingContinuation { cont in
            continuation = cont
            let session = URLSession(
                configuration: .default, delegate: self,
                delegateQueue: nil)
            self.session = session
            let task = session.downloadTask(with: url)
            self.task = task
            task.resume()
        }
    }

    func cancel() {
        task?.cancel()
    }

    private func finish(_ result: Result<Void, Error>) {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        switch result {
        case .success: continuation?.resume()
        case .failure(let error):
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        onProgress?(totalBytesWritten)
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response
            as? HTTPURLResponse, http.statusCode != 200 {
            finish(.failure(VoiceModelError.badFile(
                "服务器返回 \(http.statusCode)，请稍后重试")))
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(
                at: location, to: destination)
            finish(.success(()))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled {
            finish(.failure(CancellationError()))
        } else {
            finish(.failure(error))
        }
    }
}
