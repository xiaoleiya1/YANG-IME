#if YANG_REMOTE
import AVFoundation
import CryptoKit
import PhotosUI
import SwiftUI
import UIKit
import Vision

/// 扫码/相册中转 (8.3, full app only — compiled out of the
/// keyboard app via YANG_FULL): the Honor phone stays home
/// online, only the iPhone is carried. Scan a QR/barcode (or
/// type / paste / pick a photo) here, one tap sends it to
/// the 安卓设备 through the agent command queue: links
/// open there, serials fill the focused search box, photos
/// land in its album (Pictures/YANG扫码）. Android offline =
/// queued on the server up to 7 days, delivered on reconnect;
/// the status line says which happened, never silent.
struct RelayView: View {
    var onBack: (() -> Void)? = nil

    @State private var scannedText = ""
    @State private var scannedKind = "manual"
    @State private var manualText = ""
    @State private var openChoice = ""
    @State private var customApp = ""
    @State private var photo: UIImage?
    @State private var photoCode = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showScanner = false
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var sending = false
    @State private var statusLine = ""
    @State private var statusOK: Bool?
    @State private var online: Bool?
    @State private var history: [HistoryItem] = []
    @State private var pollTask: Task<Void, Never>?

    private struct HistoryItem: Decodable, Identifiable {
        var id: String
        var type: String?
        var label: String?
        var detail: String?
        var status: String?
        var result: String?
        var error: String?
        var createdAt: Double?
        enum CodingKeys: String, CodingKey {
            case id, type, label, detail, status, result, error
            case createdAt = "created_at"
        }
        var statusText: String {
            switch status {
            case "done": return result?.isEmpty == false
                ? result! : "已送达"
            case "error": return error?.isEmpty == false
                ? error! : "发送失败"
            case "dispatched": return "安卓设备 正在处理…"
            default: return "已排队，等安卓设备 上线"
            }
        }
    }

    private struct HistoryReply: Decodable {
        var items: [HistoryItem]
        var wsConnected: Bool?
        enum CodingKeys: String, CodingKey {
            case items
            case wsConnected = "ws_connected"
        }
    }

    private var contentText: String {
        let scanned = scannedText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return scanned.isEmpty
            ? manualText.trimmingCharacters(
                in: .whitespacesAndNewlines)
            : scanned
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading,
                   spacing: YangLayout.gap) {
                header
                scanCard
                if !scannedText.isEmpty { scannedCard }
                manualCard
                openAppCard
                photoCard
                if !statusLine.isEmpty { statusCard }
                historyCard
            }
            .padding(.horizontal, YangLayout.margin)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showScanner) {
            RelayScannerView { text, kind in
                scannedText = text
                scannedKind = kind
                showScanner = false
                statusLine = ""
                statusOK = nil
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotos,
                      selection: $photoItem,
                      matching: .images)
        .sheet(isPresented: $showCamera) {
            RelayCameraPicker { image in
                setPhoto(image)
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(
                        type: Data.self),
                   let image = UIImage(data: data) {
                    setPhoto(image)
                } else {
                    statusLine = "这张照片读不出来，换一张试试"
                    statusOK = false
                }
                photoItem = nil
            }
        }
        .task { await refresh() }
        .onDisappear { pollTask?.cancel() }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 10) {
            if let onBack {
                Button {
                    onBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .frame(width: 36, height: 36)
                        .glassCard(radius: 18, interactive: true)
                }
                .buttonStyle(.plain)
            }
            Text("扫码中转")
                .font(.title2.weight(.bold))
                .foregroundStyle(YangTheme.text)
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(online == true
                          ? YangTheme.accent
                          : YangTheme.secondary)
                    .frame(width: 8, height: 8)
                Text(online == nil ? "安卓设备 状态读取中"
                     : online == true
                        ? "安卓设备 在线"
                        : "安卓设备 离线 · 可排队")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassCard(radius: 16)
        }
    }

    private var scanCard: some View {
        Button {
            showScanner = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(YangTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("扫二维码 / 条码")
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                    Text("扫到后一键发到家里的安卓设备")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: YangLayout.radiusCard,
                       interactive: true)
            .contentShape(RoundedRectangle(
                cornerRadius: YangLayout.radiusCard))
        }
        .buttonStyle(.plain)
    }

    private var scannedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kindLabel(scannedKind, text: scannedText))
                .font(.caption.weight(.semibold))
                .foregroundStyle(YangTheme.accent)
            Text(scannedText)
                .font(.body)
                .foregroundStyle(YangTheme.text)
                .textSelection(.enabled)
            HStack(spacing: 10) {
                sendButton(title: "发送到安卓设备") {
                    Task { await sendScan() }
                }
                Button("重新扫") { showScanner = true }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.accent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private var manualCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("手动输入")
                .font(.headline)
                .foregroundStyle(YangTheme.text)
            TextField("串号、链接或任意文本",
                      text: $manualText, axis: .vertical)
                .lineLimit(1...3)
                .padding(12)
                .glassCard(radius: YangLayout.radiusRow)
            HStack(spacing: 10) {
                sendButton(title: "发送到安卓设备") {
                    Task { await sendScan() }
                }
                .disabled(contentText.isEmpty)
                Button("从剪贴板填入") {
                    if let text = UIPasteboard.general.string {
                        manualText = text
                        scannedText = ""
                        scannedKind = "manual"
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(YangTheme.accent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private var openAppCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("在安卓设备 上打开")
                .font(.headline)
                .foregroundStyle(YangTheme.text)
            Text("不选就自动处理：链接直接打开，串号填入当前搜索框，其余复制。选了软件会先打开它再填入。")
                .font(.caption)
                .foregroundStyle(YangTheme.secondary)
            let choices = ["", "荣耀加", "微信", "企业微信",
                           "支付宝", "custom"]
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(),
                                        spacing: 8),
                    count: 3),
                spacing: 8) {
                ForEach(choices, id: \.self) { choice in
                    Button {
                        openChoice = choice
                    } label: {
                        Text(choice.isEmpty ? "自动"
                             : choice == "custom"
                                ? "其他软件" : choice)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(
                                openChoice == choice
                                    ? YangTheme.onAccent
                                    : YangTheme.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                openChoice == choice
                                    ? YangTheme.accent
                                    : YangTheme.cardFill)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if openChoice == "custom" {
                TextField("软件名或包名，如 淘宝",
                          text: $customApp)
                    .padding(12)
                    .glassCard(radius: YangLayout.radiusRow)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private var photoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("相册中转")
                .font(.headline)
                .foregroundStyle(YangTheme.text)
            Text("照片发到安卓设备 的相册（Pictures/YANG扫码），二维码截图也能在那边打开。")
                .font(.caption)
                .foregroundStyle(YangTheme.secondary)
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity,
                           maxHeight: 260)
                    .clipShape(RoundedRectangle(
                        cornerRadius: YangLayout.radiusRow))
                if !photoCode.isEmpty {
                    Text("图里识别到：\(photoCode)")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(2)
                }
                HStack(spacing: 10) {
                    sendButton(title: "发送图片到相册") {
                        Task { await sendPhoto() }
                    }
                    if !photoCode.isEmpty {
                        Button("只发识别内容") {
                            scannedText = photoCode
                            scannedKind = "qr"
                            Task { await sendScan() }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.accent)
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    showPhotos = true
                } label: {
                    Label("选图", systemImage: "photo.on.rectangle")
                        .font(.subheadline.weight(.medium))
                }
                Button {
                    showCamera = true
                } label: {
                    Label("拍照", systemImage: "camera")
                        .font(.subheadline.weight(.medium))
                }
                .disabled(!UIImagePickerController
                    .isSourceTypeAvailable(.camera))
            }
            .foregroundStyle(YangTheme.accent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private var statusCard: some View {
        HStack(spacing: 10) {
            if sending {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: statusOK == true
                      ? "checkmark.circle.fill"
                      : statusOK == false
                        ? "exclamationmark.circle.fill"
                        : "clock.fill")
                    .foregroundStyle(statusOK == false
                                     ? Color.red
                                     : YangTheme.accent)
            }
            Text(statusLine)
                .font(.subheadline)
                .foregroundStyle(YangTheme.text)
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近发送")
                    .font(.headline)
                    .foregroundStyle(YangTheme.text)
                Spacer()
                if !history.isEmpty {
                    Button("清除历史") {
                        Task { await clearHistory() }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(YangTheme.secondary)
                }
            }
            if history.isEmpty {
                Text("还没有发送记录")
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
            } else {
                ForEach(history.prefix(10)) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName:
                                item.type == "relay_image"
                                ? "photo" : "qrcode")
                            .foregroundStyle(YangTheme.accent)
                            .frame(width: 20)
                        VStack(alignment: .leading,
                               spacing: 2) {
                            Text("\(item.label ?? "中转")"
                                 + " · \(item.detail ?? "")")
                                .font(.subheadline)
                                .foregroundStyle(YangTheme.text)
                            Text(item.statusText)
                                .font(.caption)
                                .foregroundStyle(
                                    YangTheme.secondary)
                        }
                        Spacer()
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private func sendButton(
        title: String,
        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(sending ? "发送中…" : title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.onAccent)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(YangTheme.accent)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(sending)
    }

    // MARK: - Classify

    private func kindLabel(_ kind: String,
                           text: String) -> String {
        switch classify(text, scannedKind: kind) {
        case "url": return "链接"
        case "serial": return "串号 / 条码"
        case "qr": return "二维码"
        case "barcode": return "条码"
        default: return "文本"
        }
    }

    /// What the Android should do with it: links open,
    /// serial-shaped content fills the search box, the rest
    /// is copied. The scanned symbology only breaks ties.
    private func classify(_ text: String,
                          scannedKind: String) -> String {
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if trimmed.range(
            of: "^[A-Za-z][A-Za-z0-9+.-]{1,30}://\\S+$",
            options: .regularExpression) != nil {
            return "url"
        }
        if trimmed.range(
            of: "^[A-Za-z0-9][A-Za-z0-9\\-_/]{5,63}$",
            options: .regularExpression) != nil {
            return "serial"
        }
        // Validator set is url/serial/qr/barcode/text;
        // "manual" (typed/pasted) must land as text.
        return scannedKind == "qr"
            || scannedKind == "barcode"
            ? scannedKind : "text"
    }

    private var openPkg: String {
        openChoice == "custom"
            ? customApp.trimmingCharacters(
                in: .whitespaces)
            : openChoice
    }

    // MARK: - Send

    private func sendScan() async {
        let text = contentText
        guard !text.isEmpty, !sending else { return }
        let kind = classify(text, scannedKind: scannedKind)
        var body: [String: Any] = [
            "type": "relay_scan", "text": text, "kind": kind,
        ]
        if !openPkg.isEmpty { body["open_pkg"] = openPkg }
        YangAPI.diag("relay_scan_send",
                     "kind=\(kind) chars=\(text.count)")
        await sendCommand(body, label: "扫码内容")
    }

    private func sendPhoto() async {
        guard let photo, !sending else { return }
        sending = true
        statusOK = nil
        statusLine = "正在上传图片…"
        do {
            guard let jpeg = Self.relayJPEG(photo) else {
                throw YangAPI.APIError(
                    message: "这张图片处理失败，换一张试试")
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
                throw YangAPI.APIError(
                    message: "服务器没收下图片，请重试")
            }
            YangAPI.diag("relay_image_send",
                         "size=\(jpeg.count)")
            sending = false
            await sendCommand([
                "type": "relay_image",
                "image_id": imageID,
                "sha256": sha,
                "size": jpeg.count,
            ], label: "图片")
        } catch {
            sending = false
            statusOK = false
            statusLine = YangAPI.friendly(error)
        }
    }

    /// Queue one relay command and report honestly: done /
    /// error from the phone, or queued-while-offline (then a
    /// background poll flips the line when it lands).
    private func sendCommand(_ body: [String: Any],
                             label: String) async {
        sending = true
        statusOK = nil
        statusLine = online == true
            ? "正在发到安卓设备…"
            : "正在排队…"
        do {
            let view = try await YangAPI.json(
                "/api/agent/command?wait=8", method: "POST",
                body: body, authorized: true)
            sending = false
            apply(view, label: label)
            await refresh()
        } catch {
            sending = false
            statusOK = false
            statusLine = YangAPI.friendly(error)
        }
    }

    private func apply(_ view: [String: Any],
                       label: String) {
        switch view["status"] as? String {
        case "done":
            statusOK = true
            let result = view["result"] as? [String: Any]
            statusLine = (result?["message"] as? String)
                ?? (view["result"] as? String)
                ?? "\(label)已送达安卓设备"
        case "error":
            statusOK = false
            statusLine = view["error"] as? String
                ?? "安卓设备 执行失败，请重试"
        default:
            statusOK = nil
            statusLine = "安卓设备 暂时离线，\(label)已排队，"
                + "它上线后自动送达（保留 7 天）"
            if let id = view["id"] as? String {
                poll(id: id, label: label)
            }
        }
        if let ws = view["ws_connected"] as? Bool {
            online = ws
        }
    }

    private func poll(id: String, label: String) {
        pollTask?.cancel()
        pollTask = Task {
            for _ in 0..<8 {
                if Task.isCancelled { return }
                guard let view = try? await YangAPI.json(
                    "/api/agent/command?id=\(id)&wait=15",
                    authorized: true) else { return }
                let status = view["status"] as? String
                if status == "done" || status == "error" {
                    apply(view, label: label)
                    await refresh()
                    return
                }
            }
        }
    }

    // MARK: - Photo helpers

    private func setPhoto(_ image: UIImage) {
        photo = image
        photoCode = Self.detectCode(image) ?? ""
        statusLine = ""
        statusOK = nil
    }

    /// Long edge ~1600 JPEG: QR screenshots stay scannable
    /// on the other phone, uploads stay small on 2Mbit.
    private static func relayJPEG(_ image: UIImage) -> Data? {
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
        var data = target.jpegData(
            compressionQuality: quality)
        while let current = data,
              current.count > 7_500_000, quality > 0.3 {
            quality -= 0.15
            data = target.jpegData(
                compressionQuality: quality)
        }
        return data
    }

    private static func detectCode(_ image: UIImage)
        -> String? {
        guard let cgImage = image.cgImage else { return nil }
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(
            cgImage: cgImage, options: [:])
        try? handler.perform([request])
        return request.results?
            .compactMap { $0.payloadStringValue }
            .first { !$0.isEmpty }
    }

    // MARK: - History / status

    private func refresh() async {
        if let reply = try? await YangAPI.decode(
                HistoryReply.self, "/api/relay/history",
                authorized: true) {
            history = reply.items
            if let ws = reply.wsConnected { online = ws }
        }
    }

    private func clearHistory() async {
        _ = try? await YangAPI.json(
            "/api/relay/clear", method: "POST",
            body: [:], authorized: true)
        await refresh()
    }
}

// MARK: - Scanner (AVCapture QR + barcodes)

private struct RelayScannerView: UIViewControllerRepresentable {
    var onCode: (String, String) -> Void

    func makeUIViewController(context: Context)
        -> RelayScannerController {
        let controller = RelayScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(
        _ controller: RelayScannerController,
        context: Context) {}

    static func dismantleUIViewController(
        _ controller: RelayScannerController,
        coordinator: ()) {
        controller.stop()
    }
}

private final class RelayScannerController:
        UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String, String) -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var delivered = false
    private let hint = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        hint.text = "对准二维码或条码"
        hint.textColor = .white
        hint.font = .systemFont(ofSize: 16, weight: .medium)
        hint.textAlignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)
        NSLayoutConstraint.activate([
            hint.leadingAnchor.constraint(
                equalTo: view.leadingAnchor, constant: 24),
            hint.trailingAnchor.constraint(
                equalTo: view.trailingAnchor, constant: -24),
            hint.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                constant: -36),
        ])
        let close = UIButton(type: .system)
        close.setTitle("取消", for: .normal)
        close.titleLabel?.font = .systemFont(
            ofSize: 17, weight: .semibold)
        close.tintColor = .white
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addTarget(self, action: #selector(closeTapped),
                        for: .touchUpInside)
        view.addSubview(close)
        NSLayoutConstraint.activate([
            close.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor,
                constant: 12),
            close.leadingAnchor.constraint(
                equalTo: view.leadingAnchor, constant: 20),
        ])
        switch AVCaptureDevice.authorizationStatus(
                for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) {
                [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configure()
                    } else {
                        self?.hint.text =
                            "没开相机权限，去设置里打开后重试"
                    }
                }
            }
        default:
            hint.text = "没开相机权限，去设置里打开后重试"
        }
    }

    @objc private func closeTapped() {
        stop()
        dismiss(animated: true)
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(
                for: .video),
              let input = try? AVCaptureDeviceInput(
                device: device),
              session.canAddInput(input) else {
            hint.text = "相机打不开，请重试"
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(
            self, queue: .main)
        output.metadataObjectTypes = [
            .qr, .ean13, .ean8, .code128, .code39,
            .code93, .upce, .pdf417, .aztec, .dataMatrix,
            .itf14, .interleaved2of5,
        ].filter { output.availableMetadataObjectTypes
            .contains($0) }
        let layer = AVCaptureVideoPreviewLayer(
            session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        preview = layer
        DispatchQueue.global(qos: .userInitiated).async {
            [session] in session.startRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    func stop() {
        if session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async {
                [session] in session.stopRunning()
            }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection) {
        guard !delivered,
              let object = metadataObjects.first
                as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue,
              !value.isEmpty else { return }
        delivered = true
        UINotificationFeedbackGenerator()
            .notificationOccurred(.success)
        stop()
        onCode?(value,
                object.type == .qr ? "qr" : "barcode")
    }
}

// MARK: - Camera photo picker

struct RelayCameraPicker:
        UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, dismiss: dismiss)
    }

    func makeUIViewController(context: Context)
        -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(
        _ picker: UIImagePickerController,
        context: Context) {}

    final class Coordinator: NSObject,
            UIImagePickerControllerDelegate,
            UINavigationControllerDelegate {
        let onImage: (UIImage) -> Void
        let dismiss: DismissAction

        init(onImage: @escaping (UIImage) -> Void,
             dismiss: DismissAction) {
            self.onImage = onImage
            self.dismiss = dismiss
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info:
                [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage]
                    as? UIImage {
                onImage(image)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(
            _ picker: UIImagePickerController) {
            dismiss()
        }
    }
}
#endif
