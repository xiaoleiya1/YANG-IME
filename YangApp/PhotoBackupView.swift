import CryptoKit
import Photos
import SwiftUI
import UIKit

/// Album backup into the drive （相册备份）: incremental, hash-
/// deduped upload of this iPhone's photos to
/// /tools/drive/api/backup/*, archived server-side under
/// 相册备份/iPhone/<YYYY-MM>/. State (asset id -> hash +
/// modification date) persists locally, so an interrupted backup
/// resumes where it left off; the server re-verifies every hash
/// and treats an already-stored photo as a no-op success.
/// "清除已备份照片" only deletes assets whose hash the server
/// confirms it holds, after an in-app confirmation and the
/// system PhotoKit confirmation. Android album backup uses the
/// same server endpoints with the Android device token; its
/// count is shown here read-only.
@MainActor
final class PhotoBackupManager: ObservableObject {
    /// Shared: the view disappears when navigating into a
    /// folder, and a fresh manager on return showed
    /// running=false mid-backup and allowed a second
    /// concurrent run racing the same state file.
    static let shared = PhotoBackupManager()
    @Published var authStatus: PHAuthorizationStatus =
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var total = 0
    @Published var backed = 0
    @Published var serverIOS = 0
    @Published var serverAndroid = 0
    @Published var running = false
    @Published var progressDone = 0
    @Published var progressTotal = 0
    @Published var statusText = ""
    @AppStorage("yang-photo-backup-auto") var autoBackup = false

    struct Entry: Codable {
        var hash: String
        var modified: Double
    }

    private var entries: [String: Entry] = [:]
    // Backup route snapshot for the current run, from
    // /api/storage/settings + /status: target pc/both uploads
    // LAN-direct to the PC first, server relay only as fallback.
    private var routeTarget = "server"
    private var routeLanURL: String?
    private var routeLanToken: String?
    private var routePCOnline = false
    private var cancelRequested = false
    private var sincePersist = 0
    private var lastProgressPublish = Date.distantPast

    private var storeURL: URL {
        let dir = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask).first!
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("photo-backup.json")
    }

    init() {
        if let data = try? Data(contentsOf: storeURL),
           let decoded = try? JSONDecoder().decode(
               [String: Entry].self, from: data) {
            entries = decoded
        }
    }

    private static let persistQueue = DispatchQueue(
        label: "yang.photo-backup", qos: .utility)

    private func persist() {
        // Encode + write off-main (5.2): entries grow to
        // thousands and this ran during backup on main.
        let snapshot = entries
        let url = storeURL
        Self.persistQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func isBacked(_ assetID: String) -> Bool {
        entries[assetID] != nil
    }

    /// Assets that clearBacked would delete, for preview.
    func backedAssets() -> [PHAsset] {
        Self.fetchAssets().filter { asset in
            guard let entry = entries[asset.localIdentifier]
            else { return false }
            return entry.modified
                == (asset.modificationDate?
                    .timeIntervalSince1970 ?? 0)
                && !asset.mediaSubtypes.contains(.photoLive)
        }.reversed()
    }

    var authorized: Bool {
        authStatus == .authorized || authStatus == .limited
    }

    func refresh() async {
        authStatus = PHPhotoLibrary.authorizationStatus(
            for: .readWrite)
        if authorized {
            let assets = Self.fetchAssets()
            // Prune state for photos deleted outside the app
            // (full access only: a limited selection is a
            // subset, pruning against it would lose state).
            if authStatus == .authorized {
                let live = Set(assets.map(\.localIdentifier))
                let before = entries.count
                entries = entries.filter { live.contains($0.key) }
                if entries.count != before { persist() }
            }
            total = assets.count
            backed = assets.filter { asset in
                guard let entry = entries[asset.localIdentifier]
                else { return false }
                return entry.modified
                    == (asset.modificationDate?
                        .timeIntervalSince1970 ?? 0)
            }.count
        }
        if let object = try? await YangAPI.json(
            "/tools/drive/api/backup/status", authorized: true),
           let devices = object["devices"] as? [String: Any] {
            serverIOS = ((devices["ios"] as? [String: Any])?["count"]
                         as? NSNumber)?.intValue ?? serverIOS
            serverAndroid = ((devices["android"]
                              as? [String: Any])?["count"]
                             as? NSNumber)?.intValue ?? serverAndroid
        }
    }

    func requestAndBackup() async {
        if !authorized {
            authStatus = await PHPhotoLibrary
                .requestAuthorization(for: .readWrite)
            await refresh()
            guard authorized else {
                statusText = "没有相册权限，无法备份"
                YangAPI.diag("album_backup_no_permission")
                return
            }
        }
        await backupNow()
    }

    func cancel() { cancelRequested = true }

    func backupNow() async {
        guard authorized, !running else { return }
        running = true
        cancelRequested = false
        defer {
            running = false
            Task { @MainActor in
                OngoingStore.shared.end(id: "backup")
            }
        }
        // Keep uploading briefly if the app is backgrounded; the
        // persisted state makes the next foreground run resume.
        var backgroundID = UIBackgroundTaskIdentifier.invalid
        backgroundID = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(backgroundID)
        }
        defer {
            if backgroundID != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundID)
            }
        }
        let assets = Self.fetchAssets()
        total = assets.count
        let pending = assets.filter { asset in
            guard let entry = entries[asset.localIdentifier]
            else { return true }
            return entry.modified
                != (asset.modificationDate?
                    .timeIntervalSince1970 ?? 0)
        }
        progressTotal = pending.count
        progressDone = 0
        if pending.isEmpty {
            statusText = total == 0 ? "暂无照片" : "已全部备份"
            await refresh()
            return
        }
        await fetchRoute()
        var failed = 0
        var doneCount = 0
        for asset in pending {
            if cancelRequested {
                statusText = "已暂停，下次继续"
                break
            }
            do {
                try await backup(asset)
            } catch is CancellationError {
                statusText = "已暂停，下次继续"
                break
            } catch {
                failed += 1
            }
            doneCount += 1
            // Publish at most twice a second (5.2): every
            // photo used to re-render the album grid (it
            // observes this manager) plus the shell capsule.
            let now = Date()
            if doneCount >= progressTotal
                || now.timeIntervalSince(lastProgressPublish)
                    >= 0.5 {
                lastProgressPublish = now
                progressDone = doneCount
                statusText = "正在备份 \(doneCount)/\(progressTotal)"
                    + (failed > 0 ? " · \(failed) 张失败" : "")
                let done = doneCount
                let totalCount = progressTotal
                OngoingStore.shared.set(
                    id: "backup", title: "相册备份",
                    detail: "\(done)/\(totalCount)",
                    progress: totalCount > 0
                        ? Double(done) / Double(totalCount) : nil,
                    priority: 80, route: "album")
            }
        }
        progressDone = doneCount
        if !cancelRequested {
            statusText = failed == 0
                ? "备份完成" : "备份完成，\(failed) 张失败，下次重试"
            YangAPI.diag(failed == 0 ? "album_backup_done"
                                     : "album_backup_partial",
                         "done=\(progressDone) "
                         + "total=\(progressTotal) "
                         + "failed=\(failed)")
        } else {
            YangAPI.diag("album_backup_paused",
                         "done=\(progressDone) "
                         + "total=\(progressTotal)")
        }
        persist()
        await refresh()
    }

    private func backup(_ asset: PHAsset) async throws {
        let (data, filename) = try await Self.originalData(asset)
        // Pause must bite between the (possibly long iCloud)
        // download and the upload, not only between assets.
        if cancelRequested { throw CancellationError() }
        let hash = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }.joined()
        if routeTarget == "pc" || routeTarget == "both" {
            var onPC = false
            if routePCOnline, let lanURL = routeLanURL,
               let lanToken = routeLanToken {
                onPC = (try? await lanUpload(
                    data: data, filename: filename, hash: hash,
                    asset: asset, base: lanURL, token: lanToken)) != nil
                if onPC {
                    YangAPI.diag("album_backup_lan", filename)
                }
            }
            if !onPC {
                // PC offline / not same Wi-Fi: server relay queue,
                // PC pulls it when it comes online, relay deleted
                // after hash ack (target=pc).
                try await relayUpload(data: data, filename: filename,
                                      hash: hash, asset: asset)
                YangAPI.diag("album_backup_relay", filename)
            }
            if routeTarget == "pc" {
                entries[asset.localIdentifier] = Entry(
                    hash: hash,
                    modified: asset.modificationDate?
                        .timeIntervalSince1970 ?? 0)
                sincePersist += 1
                if sincePersist >= 20 {
                    sincePersist = 0
                    persist()
                }
                return
            }
            // both: fall through to the server copy below.
        }
        // Dedup check first: a reinstall / duplicate photo costs
        // no upload bandwidth.
        let check = try await YangAPI.json(
            "/tools/drive/api/backup/check", method: "POST",
            body: ["device": "ios", "hashes": [hash]],
            authorized: true)
        let existing = check["existing"] as? [String] ?? []
        if !existing.contains(hash) {
            var components = URLComponents()
            components.path = "/tools/drive/api/backup/upload"
            components.queryItems = [
                URLQueryItem(name: "device", value: "ios"),
                URLQueryItem(name: "hash", value: hash),
                URLQueryItem(name: "name", value: filename),
                URLQueryItem(
                    name: "taken_at",
                    value: String(Int(asset.creationDate?
                        .timeIntervalSince1970 ?? 0))),
                URLQueryItem(name: "asset_id",
                             value: asset.localIdentifier),
            ]
            let url = URL(string: YangAPI.base.absoluteString
                          + components.path + "?"
                          + (components.percentEncodedQuery ?? ""))!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/octet-stream",
                             forHTTPHeaderField: "Content-Type")
            if let token = YangAPI.deviceToken {
                request.setValue("Bearer " + token,
                                 forHTTPHeaderField: "Authorization")
            }
            request.timeoutInterval = 120
            request.httpBody = data
            _ = try await YangAPI.data(request)
        }
        entries[asset.localIdentifier] = Entry(
            hash: hash,
            modified: asset.modificationDate?
                .timeIntervalSince1970 ?? 0)
        // Rewriting the whole state file per photo is
        // O(n^2) on a large library; batch it. The end of
        // backupNow persists the remainder.
        sincePersist += 1
        if sincePersist >= 20 {
            sincePersist = 0
            persist()
        }
        // backed is recounted by refresh() at the end;
        // incrementing here double-counted re-backed edits.
    }

    private func fetchRoute() async {
        routeTarget = "server"
        routeLanURL = nil
        routeLanToken = nil
        routePCOnline = false
        if let object = try? await YangAPI.json(
            "/api/storage/settings", authorized: true) {
            let dict = StorageParse.merged(object)
            if let raw = StorageParse.string(dict, ["target"]) {
                routeTarget = StorageView.normalizedTarget(raw)
            }
        }
        if routeTarget != "server",
           let object = try? await YangAPI.json(
               "/api/storage/status", authorized: true) {
            let status = StorageStatus.parse(object)
            routePCOnline = status.online == true
            routeLanURL = status.lanURL
            routeLanToken = status.lanToken
        }
        YangAPI.diag("album_backup_route",
                     routeTarget + (routePCOnline ? " pc-online" : ""))
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"; return f
    }()

    private func albumRel(_ asset: PHAsset, _ filename: String) -> String {
        let month = Self.monthFormatter.string(
            from: asset.creationDate ?? Date())
        return "iPhone/\(month)/\(filename)"
    }

    /// Chunked LAN-direct upload to the PC storage node (:8772),
    /// same protocol the Windows client serves. Throws on any
    /// failure so the caller falls back to the server relay.
    private func lanUpload(data: Data, filename: String, hash: String,
                           asset: PHAsset, base: String,
                           token: String) async throws {
        func request(_ path: String, body: Data?,
                     json: Bool = false) async throws -> [String: Any] {
            guard let url = URL(string: base + path) else {
                throw YangAPI.APIError(message: "局域网地址无效")
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue(token, forHTTPHeaderField: "X-Yang-Key")
            req.timeoutInterval = 30
            if json {
                req.setValue("application/json",
                             forHTTPHeaderField: "Content-Type")
            }
            req.httpBody = body
            let (respData, response) = try await YangNet.session
                .data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200
            else {
                throw YangAPI.APIError(message: "局域网直传失败")
            }
            return (try? JSONSerialization.jsonObject(with: respData))
                as? [String: Any] ?? [:]
        }
        let initBody = try JSONSerialization.data(withJSONObject: [
            "name": albumRel(asset, filename), "size": data.count,
            "sha256": hash, "kind": "album",
        ])
        let initResp = try await request("/upload/init",
                                         body: initBody, json: true)
        guard let id = initResp["id"] as? String else {
            throw YangAPI.APIError(message: "局域网直传失败")
        }
        let chunkSize = (initResp["chunk_size"] as? NSNumber)?
            .intValue ?? (1 << 20)
        let received = Set((initResp["received"] as? [NSNumber] ?? [])
            .map { $0.intValue })
        let chunks = data.isEmpty ? 0
            : (data.count + chunkSize - 1) / chunkSize
        for index in 0..<chunks where !received.contains(index) {
            if cancelRequested { throw CancellationError() }
            let start = index * chunkSize
            let end = min(start + chunkSize, data.count)
            _ = try await request(
                "/upload/chunk?id=\(id)&index=\(index)",
                body: data.subdata(in: start..<end))
        }
        _ = try await request("/upload/complete",
                              body: try JSONSerialization.data(
                                  withJSONObject: ["id": id]),
                              json: true)
    }

    /// Server relay upload (target=pc/both, PC unreachable):
    /// chunked into /api/storage/upload/*, PC pulls + acks.
    private func relayUpload(data: Data, filename: String, hash: String,
                             asset: PHAsset) async throws {
        let initResp = try await YangAPI.json(
            "/api/storage/upload/init", method: "POST",
            body: ["name": filename,
                   "rel_path": "相册/" + albumRel(asset, filename),
                   "size": data.count, "sha256": hash,
                   "kind": "album"],
            authorized: true)
        guard let id = (initResp["upload_id"] as? String)
                ?? (initResp["job_id"] as? String)
                ?? (initResp["id"] as? String) else {
            throw YangAPI.APIError(message: "中转上传失败")
        }
        let chunkSize = 1 << 20
        let chunks = data.isEmpty ? 0
            : (data.count + chunkSize - 1) / chunkSize
        for index in 0..<chunks {
            if cancelRequested { throw CancellationError() }
            let start = index * chunkSize
            let end = min(start + chunkSize, data.count)
            var req = YangAPI.request(
                "/api/storage/upload/chunk?id=\(id)&index=\(index)",
                method: "POST", authorized: true)
            req.setValue("application/octet-stream",
                         forHTTPHeaderField: "Content-Type")
            req.httpBody = data.subdata(in: start..<end)
            req.timeoutInterval = 120
            _ = try await YangAPI.data(req)
        }
        _ = try await YangAPI.json(
            "/api/storage/upload/complete", method: "POST",
            body: ["id": id], authorized: true)
    }

    /// Delete locally only what the server confirms it holds.
    /// Returns how many were deleted (system dialog included).
    func clearBacked() async -> Int {
        guard authorized, !running else { return 0 }
        // Only the exact version that was backed up: a photo
        // edited since backup has a confirmed old hash on
        // the server, and deleting it would lose the edit.
        // Live Photos are excluded too — only the still was
        // backed up, deleting loses the motion part.
        let all = Self.fetchAssets()
        let excludedLive = all.filter { asset in
            entries[asset.localIdentifier] != nil
                && asset.mediaSubtypes.contains(.photoLive)
        }.count
        let assets = all.filter { asset in
            guard let entry = entries[asset.localIdentifier]
            else { return false }
            return entry.modified
                == (asset.modificationDate?
                    .timeIntervalSince1970 ?? 0)
                && !asset.mediaSubtypes.contains(.photoLive)
        }
        guard !assets.isEmpty else { return 0 }
        // Server re-verification, in batches.
        var confirmed = Set<String>()
        let hashes = assets.compactMap {
            entries[$0.localIdentifier]?.hash }
        for chunk in stride(from: 0, to: hashes.count, by: 500) {
            let batch = Array(hashes[chunk..<min(
                chunk + 500, hashes.count)])
            guard let object = try? await YangAPI.json(
                "/tools/drive/api/backup/check", method: "POST",
                body: ["device": "ios", "hashes": batch],
                authorized: true),
                  let existing = object["existing"] as? [String]
            else {
                statusText = "服务器确认失败，未删除任何照片"
                return 0
            }
            confirmed.formUnion(existing)
        }
        let deletable = assets.filter {
            confirmed.contains(
                entries[$0.localIdentifier]?.hash ?? "")
        }
        guard !deletable.isEmpty else {
            statusText = "服务器上没有可确认的备份，未删除"
            return 0
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(
                    deletable as NSArray)
            }
        } catch {
            statusText = "已取消删除"
            return 0
        }
        for asset in deletable {
            entries.removeValue(forKey: asset.localIdentifier)
        }
        persist()
        statusText = "已清除 \(deletable.count) 张已备份照片"
            + (excludedLive > 0
               ? " · \(excludedLive) 张实况照片保留" : "")
        await refresh()
        return deletable.count
    }

    private static func fetchAssets() -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [
            NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: .image,
                                         options: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        return assets
    }

    private static func originalData(
        _ asset: PHAsset) async throws -> (Data, String) {
        let resources = PHAssetResource.assetResources(for: asset)
        // Edited photo: fullSizePhoto is the current render;
        // .photo is the pre-edit original. Prefer current.
        guard let resource = resources.first(where: {
            $0.type == .fullSizePhoto
        }) ?? resources.first(where: {
            $0.type == .photo
        }) ?? resources.first else {
            throw YangAPI.APIError(message: "读不到原图")
        }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        var collected = Data()
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().requestData(
                for: resource, options: options,
                dataReceivedHandler: { chunk in
                    collected.append(chunk)
                },
                completionHandler: { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                })
        }
        return (collected, resource.originalFilename)
    }
}

struct PhotoBackupView: View {
    var toast: ToastCenter

    @StateObject private var manager = PhotoBackupManager.shared
    @State private var confirmClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("相册备份")
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                Spacer()
                if manager.running {
                    Button("暂停") { manager.cancel() }
                        .font(.subheadline)
                        .yangGlassButton()
                } else {
                    Button(manager.authorized ? "立即备份" : "开启备份") {
                        Task { await manager.requestAndBackup() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .yangGlassButton(prominent: true)
                }
            }
            if manager.running, manager.progressTotal > 0 {
                ProgressView(
                    value: Double(manager.progressDone),
                    total: Double(manager.progressTotal))
                    .tint(YangTheme.accent)
            }
            HStack {
                Text("自动备份")
                    .foregroundStyle(YangTheme.text)
                Spacer()
                Toggle("", isOn: $manager.autoBackup)
                    .labelsHidden()
                    .tint(YangTheme.accent)
                    .onChange(of: manager.autoBackup) { on in
                        if on {
                            Task {
                                await manager.requestAndBackup()
                            }
                        } else if manager.running {
                            // Turning auto off mid-run pauses it
                            // instead of letting it finish anyway.
                            manager.cancel()
                        }
                    }
            }
            if manager.backed > 0, !manager.running {
                Button(role: .destructive) {
                    confirmClear = true
                } label: {
                    Text("清除已备份（\(manager.backed)）")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            if manager.authStatus == .denied
                || manager.authStatus == .restricted {
                Button("去系统设置开启相册权限") {
                    if let url = URL(
                        string: UIApplication
                            .openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(YangTheme.accent)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
        .task {
            await manager.refresh()
            if manager.autoBackup, manager.authorized {
                await manager.backupNow()
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didBecomeActiveNotification)) { _ in
            // Permission may have just changed in system
            // Settings; the denied state must not stick.
            Task { await manager.refresh() }
        }
        .sheet(isPresented: $confirmClear) {
            BackedPreviewSheet(manager: manager, toast: toast)
                .yangThemeScheme()
        }
    }

    private var subtitle: String {
        if !manager.authorized {
            // statusText carries the denial reason; hiding
            // it made 开启备份 look like a dead button.
            return manager.statusText.isEmpty
                ? "未开启" : manager.statusText
        }
        var text = "共 \(manager.total) 张 · 已备份 \(manager.backed) 张"
        if manager.serverIOS > 0 {
            text += " · 云端 \(manager.serverIOS) 项"
        }
        if manager.authStatus == .limited {
            text += " · 部分允许"
        }
        if !manager.statusText.isEmpty {
            text += " · " + manager.statusText
        }
        return text
    }
}


/// Preview exactly which backed-up photos will be cleared.
private struct BackedPreviewSheet: View {
    @ObservedObject var manager: PhotoBackupManager
    var toast: ToastCenter
    @Environment(\.dismiss) private var dismiss
    @State private var assets: [PHAsset] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("下面 \(assets.count) 张已备份到网盘，清除后本机删除、网盘保留，进入系统「最近删除」。")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                    LazyVGrid(columns: Array(
                        repeating: GridItem(.flexible(), spacing: 6),
                        count: 4), spacing: 6) {
                        ForEach(assets, id: \.localIdentifier) { asset in
                            BackedThumb(asset: asset)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("已备份照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("清除 \(assets.count) 张", role: .destructive) {
                        Task {
                            let count = await manager.clearBacked()
                            dismiss()
                            if count > 0 {
                                toast.show("已清除 \(count) 张，网盘里仍有备份")
                            }
                        }
                    }
                }
            }
        }
        .onAppear { assets = manager.backedAssets() }
    }
}

private struct BackedThumb: View {
    var asset: PHAsset
    @State private var image: UIImage?
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit).overlay {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else { YangTheme.aurora.opacity(0.5) }
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(YangTheme.onAccent, YangTheme.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .bottomLeading)
                .padding(4)
        }
        }
        .clipShape(RoundedRectangle(
            cornerRadius: 12, style: .continuous))
        .task(id: asset.localIdentifier) {
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            var resumed = false
            image = await withCheckedContinuation { continuation in
                PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .aspectFill, options: options) {
                        result, _ in
                        if !resumed {
                            resumed = true
                            continuation.resume(returning: result)
                        }
                    }
            }
        }
    }
}
