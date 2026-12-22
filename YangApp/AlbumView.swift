import AVKit
import Photos
import SwiftUI
import UIKit

/// 相册 module: the backed-up album as its own page, like the
/// phone's Photos — date-grouped grid, lazy thumbnails (memory +
/// disk cache, never originals), fullscreen paging viewer with
/// pinch zoom and video playback, share/delete. Backup status,
/// auto switch and progress live at the top (PhotoBackupView).
/// Data: GET /tools/drive/api/backup/list (paginated, newest
/// first); thumbnails /thumb, originals only in the viewer.
struct AlbumItem: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var size: Double?
    var mtime: Double?
    var takenAt: Double
    var device: String?
    var kind: String
    var favorite: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, size, mtime, device, kind, favorite
        case takenAt = "taken_at"
    }

    var isVideo: Bool { kind == "video" }
    var date: Date {
        Date(timeIntervalSince1970: takenAt > 0 ? takenAt : (mtime ?? 0))
    }
}

private struct AlbumCounts: Decodable {
    var total = 0
    var ios = 0
    var android = 0
    var favorites = 0
}

private struct AlbumPage: Decodable {
    var total: Int
    var counts: AlbumCounts?
    var items: [AlbumItem]
}

/// Thumbnail cache: memory + disk, so re-entering the album and
/// scrolling back never re-downloads. Disk lives in Caches
/// (system may purge it; that only costs a re-fetch).
enum AlbumThumbCache {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 600
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()
    private static let lock = NSLock()
    private static var inflight: [String: Task<UIImage?, Never>] = [:]
    /// Grid cells are ~110pt; 320px covers @3x.
    private static let maxPixel: CGFloat = 320

    private static var dir: URL {
        let base = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("album-thumbs")
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func image(for item: AlbumItem) async -> UIImage? {
        let key = item.id as NSString
        if let hit = memory.object(forKey: key) { return hit }
        lock.lock()
        if let existing = inflight[item.id] {
            lock.unlock()
            return await existing.value
        }
        // 5.2: disk read + decode + JPEG re-encode used to
        // run on the main actor (cell .task inherits it) —
        // the album grid's scroll hitch. All of it now runs
        // detached, downsampled to cell size, deduped.
        let task = Task<UIImage?, Never>.detached(
            priority: .userInitiated) {
            let file = dir.appendingPathComponent(
                item.id + ".jpg")
            if let data = try? Data(contentsOf: file),
               let image = YangImageCache.downsample(
                   data, maxPixel: maxPixel) {
                memory.setObject(
                    image, forKey: key,
                    cost: Int(image.size.width
                              * image.size.height) * 4)
                return image
            }
            // Server thumbnail first; original only as a
            // fallback for formats ffmpeg cannot scale.
            var data = try? await YangAPI.data(YangAPI.request(
                "/tools/drive/api/thumb?id=\(item.id)"))
            if data == nil, !item.isVideo {
                data = try? await YangAPI.data(YangAPI.request(
                    "/tools/drive/api/download?id=\(item.id)&inline=1"))
            }
            guard let data,
                  let image = YangImageCache.downsample(
                      data, maxPixel: maxPixel)
            else { return nil }
            memory.setObject(
                image, forKey: key,
                cost: Int(image.size.width
                          * image.size.height) * 4)
            // Cache a scaled copy, not a multi-MB original.
            if let jpeg = image.jpegData(
                compressionQuality: 0.8) {
                try? jpeg.write(to: file, options: .atomic)
            }
            return image
        }
        inflight[item.id] = task
        lock.unlock()
        defer {
            lock.lock()
            if inflight[item.id] == task {
                inflight[item.id] = nil
            }
            lock.unlock()
        }
        return await task.value
    }

    static func evict(_ id: String) {
        memory.removeObject(forKey: id as NSString)
        try? FileManager.default.removeItem(
            at: dir.appendingPathComponent(id + ".jpg"))
    }
}

struct AlbumView: View {
    /// Inside 云空间 the merged page owns the header (and
    /// the settings gear): embedded shows no header and no
    /// back at all. Standalone (full app) keeps onBack;
    /// a standalone single gets the gear instead.
    /// onOpenSettings sits before onBack so the existing
    /// AlbumView(embedded: true) { onBack() } trailing
    /// closure in CloudView still binds to onBack.
    var embedded = false
    var onOpenSettings: () -> Void = {}
    var onBack: (() -> Void)? = nil

    @StateObject private var toast = ToastCenter()
    @ObservedObject private var manager = PhotoBackupManager.shared
    @State private var unlocked: Bool?
    @State private var tab = "cloud"
    @State private var filter = "all"
    @State private var counts = AlbumCounts()
    @State private var items: [AlbumItem] = []
    @State private var total = 0
    @State private var loading = false
    @State private var loadedOnce = false
    @State private var errorText = ""
    @State private var viewerIndex: Int?
    @State private var loadGeneration = 0

    private let pageSize = 120

    var body: some View {
        VStack(spacing: 0) {
            if !embedded {
                NativePageHeader(title: "相册", onBack: onBack) {
                    settingsButton
                }
            }
            Group {
                if unlocked == nil {
                    Spacer()
                    ProgressView().tint(YangTheme.secondary)
                    Spacer()
                } else if unlocked == false {
                    AuthGateView(title: "相册") {
                        unlocked = true
                        Task { await reload() }
                    }
                } else {
                    content
                }
            }
        }
        .background { if !embedded { YangBackground() } }
        .toastOverlay(toast)
        .task {
            guard unlocked == nil else { return }
            let ok = await YangAPI.ensureSession()
            unlocked = ok
            if ok { await reload() }
        }
        .onChange(of: manager.backed) { _ in
            Task { await reload() }
        }
        .onChange(of: manager.running) { running in
            if !running { Task { await reload() } }
        }
        .fullScreenCover(item: Binding(
            get: { viewerIndex.map { ViewerStart(index: $0) } },
            set: { viewerIndex = $0?.index })) { start in
            AlbumViewer(items: items, start: start.index,
                        toast: toast, onDeleted: { deleted in
                items.removeAll { $0.id == deleted.id }
                total = max(0, total - 1)
                AlbumThumbCache.evict(deleted.id)
            }, onFavorite: { changed in
                if let index = items.firstIndex(
                    where: { $0.id == changed.id }) {
                    items[index].favorite = changed.favorite
                }
            })
        }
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

    private struct ViewerStart: Identifiable {
        var index: Int
        var id: Int { index }
    }

    private var content: some View {
        ZStack(alignment: .bottomTrailing) {
            if tab == "local" {
                VStack(spacing: 12) {
                    tabPicker
                        .padding(.horizontal, YangLayout.margin)
                    LocalAlbumView(toast: toast)
                }
            } else {
                cloudContent
            }
            backupFAB
        }
    }

    /// 云端 / 本机 as two small glass capsules — a second
    /// full-width segmented bar under 云空间's would stack
    /// two heavy controls; this stays a quiet sub-switch.
    private var tabPicker: some View {
        HStack(spacing: 8) {
            sourceCapsule("cloud", "云端", "icloud.fill")
            sourceCapsule("local", "本机", "iphone")
            Spacer(minLength: 0)
        }
    }

    private func sourceCapsule(_ value: String, _ title: String,
                               _ symbol: String) -> some View {
        let selected = tab == value
        return Button {
            guard !selected else { return }
            YangAPI.haptic()
            withAnimation(YangMotion.spring) { tab = value }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                Text(title)
                    .font(.subheadline.weight(
                        selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? YangTheme.text
                                      : YangTheme.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassCapsule(tint: selected
                          ? YangTheme.accent.opacity(0.18) : nil)
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Bottom-right manual backup entry, like the reference
    /// cloud album's + button.
    private var backupFAB: some View {
        Menu {
            Button {
                Task {
                    await manager.requestAndBackup()
                    await reload()
                }
            } label: {
                Label(manager.running ? "备份中…" : "立即备份",
                      systemImage: "arrow.up.circle")
            }
            .disabled(manager.running)
            Toggle(isOn: $manager.autoBackup) {
                Label("自动备份", systemImage: "arrow.triangle.2.circlepath")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(YangTheme.onAccent)
                .frame(width: 54, height: 54)
                .background(YangTheme.accent, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
        .accessibilityLabel("备份")
        .padding(.trailing, 20)
        .padding(.bottom, 24)
    }

    private var personalAlbums: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("个人相册")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(YangTheme.secondary)
                .padding(.leading, 4)
            HStack(spacing: 8) {
                albumCard("全部", "photo.on.rectangle",
                          counts.total, "all")
                albumCard("收藏", "heart", counts.favorites,
                          "favorites")
                albumCard("iPhone", "iphone", counts.ios, "ios")
            }
        }
    }

    private func albumCard(_ title: String, _ symbol: String,
                           _ count: Int, _ value: String) -> some View {
        Button {
            guard filter != value else { return }
            filter = value
            Task { await reload() }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(YangTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(YangTheme.text)
                        .lineLimit(1)
                    Text("\(count) 项")
                        .font(.caption2)
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 18, interactive: true,
                       tint: filter == value
                           ? YangTheme.accent.opacity(0.16) : nil)
        }
        .buttonStyle(.plain)
    }

    private var cloudContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                tabPicker
                PhotoBackupView(toast: toast)
                personalAlbums
                if !errorText.isEmpty, items.isEmpty {
                    VStack(spacing: 10) {
                        Text(errorText)
                            .foregroundStyle(YangTheme.secondary)
                        Button("重试") { Task { await reload() } }
                            .yangGlassButton()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else if loadedOnce, items.isEmpty, !loading {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(YangTheme.accent)
                        Text(filter == "favorites" ? "还没有收藏" : "还没有备份的照片")
                            .foregroundStyle(YangTheme.secondary)
                        Text("开启上面的自动备份，照片会出现在这里")
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    ForEach(sections, id: \.title) { section in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(section.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(YangTheme.secondary)
                                .padding(.leading, 4)
                            LazyVGrid(
                                columns: [GridItem(
                                    .adaptive(minimum: 76, maximum: 110),
                                    spacing: 6)],
                                spacing: 6) {
                                ForEach(section.items) { item in
                                    AlbumCell(item: item)
                                        .onTapGesture {
                                            if let index = items
                                                .firstIndex(of: item) {
                                                viewerIndex = index
                                            }
                                        }
                                        .onAppear {
                                            if item == items.last {
                                                Task {
                                                    await loadMore()
                                                }
                                            }
                                        }
                                }
                            }
                        }
                    }
                    if loading {
                        HStack {
                            Spacer()
                            ProgressView()
                                .tint(YangTheme.secondary)
                            Spacer()
                        }
                        .padding(.vertical, 12)
                    } else if !items.isEmpty {
                        Text("共 \(total) 项")
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                }
            }
            .padding(.horizontal, YangLayout.margin)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await reload() }
    }

    private struct Section {
        var title: String
        var items: [AlbumItem]
    }

    private var sections: [Section] {
        var result: [Section] = []
        for item in items {
            let title = Self.dayTitle(item.date)
            if result.last?.title == title {
                result[result.count - 1].items.append(item)
            } else {
                result.append(Section(title: title, items: [item]))
            }
        }
        return result
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"; return f
    }()
    private static let yearDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"; return f
    }()

    static func dayTitle(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        let formatter = calendar.isDate(
            date, equalTo: Date(), toGranularity: .year)
            ? dayFormatter : yearDayFormatter
        return formatter.string(from: date)
    }

    private func reload() async {
        // Keep the current grid on screen while reloading:
        // clearing first flashed the empty state, and a
        // filter switch during an in-flight page load was
        // dropped by the loading guard, leaving a wrong
        // empty list. Generation tags stale responses.
        loadGeneration += 1
        let generation = loadGeneration
        errorText = ""
        await loadPage(offset: 0, generation: generation,
                       replace: true)
        if generation == loadGeneration { loadedOnce = true }
    }

    private func loadMore() async {
        guard !loading, items.count < total else { return }
        await loadPage(offset: items.count,
                       generation: loadGeneration,
                       replace: false)
    }

    private func loadPage(offset: Int, generation: Int,
                          replace: Bool) async {
        loading = true
        defer {
            if generation == loadGeneration { loading = false }
        }
        do {
            var query = "/tools/drive/api/backup/list?offset=\(offset)"
                + "&limit=\(pageSize)"
            if filter == "favorites" {
                query += "&favorite=1"
            } else if filter == "ios" || filter == "android" {
                query += "&device=\(filter)"
            }
            let page = try await YangAPI.decode(
                AlbumPage.self, query, authorized: true)
            guard generation == loadGeneration else { return }
            total = page.total
            if let pageCounts = page.counts {
                counts = pageCounts
            }
            if counts.total == 0, page.total > 0 {
                counts.total = page.total
                if filter == "ios" { counts.ios = page.total }
            }
            if replace {
                items = page.items
            } else {
                let known = Set(items.map(\.id))
                items += page.items.filter {
                    !known.contains($0.id)
                }
            }
            errorText = ""
        } catch {
            guard generation == loadGeneration else { return }
            YangAPI.diag("album_load_failed",
                         YangAPI.friendly(error))
            if items.isEmpty {
                errorText = "读取失败：" + YangAPI.friendly(error)
            } else {
                // A failed next page / refresh used to be
                // silent; the grid stays, say why it stalled.
                toast.show("相册读取失败："
                           + YangAPI.friendly(error)
                           + "，下拉重试")
            }
        }
    }
}

private struct AlbumCell: View {
    var item: AlbumItem
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
        ZStack(alignment: .bottomLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                YangTheme.aurora.opacity(0.5)
                Image(systemName: item.isVideo ? "film" : "photo")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(YangTheme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if item.isVideo {
                Image(systemName: "play.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(.black.opacity(0.35), in: Circle())
                    .padding(5)
            }
        }
            }
        .clipShape(RoundedRectangle(
            cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(
            cornerRadius: 12, style: .continuous))
        .task(id: item.id) {
            image = await AlbumThumbCache.image(for: item)
        }
    }
}

/// Fullscreen paging viewer: swipe between items, pinch / double
/// tap to zoom photos, videos play via the drive stream, share
/// downloads the original to the system share sheet, delete
/// moves the backup to the drive trash (recoverable there).
private struct AlbumViewer: View {
    @State private var items: [AlbumItem]
    var start: Int
    var toast: ToastCenter
    var onDeleted: (AlbumItem) -> Void
    var onFavorite: (AlbumItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var confirmDelete = false
    @State private var busy = false

    init(items: [AlbumItem], start: Int, toast: ToastCenter,
         onDeleted: @escaping (AlbumItem) -> Void,
         onFavorite: @escaping (AlbumItem) -> Void) {
        _items = State(initialValue: items)
        self.start = start
        self.toast = toast
        self.onDeleted = onDeleted
        self.onFavorite = onFavorite
        _index = State(initialValue: start)
    }

    private var current: AlbumItem? {
        items.indices.contains(index) ? items[index] : nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(items.enumerated()), id: \.element.id) {
                    offset, item in
                    AlbumPageView(item: item,
                                  active: offset == index,
                                  nearby: abs(offset - index) <= 1)
                        .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16),
                                        in: Circle())
                    }
                    .accessibilityLabel("关闭")
                    Spacer()
                    if let current {
                        VStack(spacing: 1) {
                            Text(Self.dateText(current.date))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("\(index + 1) / \(items.count)")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    Spacer()
                    Color.clear.frame(width: 38, height: 38)
                }
                Spacer()
                HStack(spacing: 28) {
                    Button {
                        Task { await toggleFavorite() }
                    } label: {
                        Image(systemName: current?.favorite == true
                              ? "heart.fill" : "heart")
                            .font(.system(size: 20))
                            // Bright mint: this viewer is always
                            // black, where the deep accent dims.
                            .foregroundStyle(current?.favorite == true
                                             ? YangTheme.mint : .white)
                    }
                    .accessibilityLabel("收藏")
                    .disabled(busy)
                    Button {
                        Task { await share() }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 20))
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("分享")
                    .disabled(busy)
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 20))
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("删除")
                    .disabled(busy)
                }
                .padding(.bottom, 10)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .alert(
            "删除这张备份？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) {
                Task { await deleteCurrent() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只删网盘里的备份（进回收站，可恢复），手机相册里的原图不受影响。")
        }
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter.string(from: date)
    }

    private func toggleFavorite() async {
        guard let current, !busy else { return }
        busy = true
        defer { busy = false }
        let target = !(current.favorite ?? false)
        do {
            _ = try await YangAPI.json(
                "/tools/drive/api/backup/favorite", method: "POST",
                body: ["id": current.id, "favorite": target],
                authorized: true)
            items[index].favorite = target
            onFavorite(items[index])
            toast.show(target ? "已收藏" : "已取消收藏")
        } catch {
            toast.show("收藏失败：" + YangAPI.friendly(error))
            YangAPI.diag("album_favorite_failed",
                         YangAPI.friendly(error))
        }
    }

    private func share() async {
        guard let current, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let data = try await YangAPI.data(YangAPI.request(
                "/tools/drive/api/download?id=\(current.id)"))
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent(current.name)
            try data.write(to: file, options: .atomic)
            presentShare([file])
        } catch {
            toast.show("分享失败：" + YangAPI.friendly(error))
            YangAPI.diag("album_share_failed",
                         YangAPI.friendly(error))
        }
    }

    private func deleteCurrent() async {
        guard let current, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await YangAPI.json(
                "/tools/drive/api/delete", method: "POST",
                body: ["ids": [current.id]], authorized: true)
            items.removeAll { $0.id == current.id }
            onDeleted(current)
            toast.show("已移到网盘回收站")
            if items.isEmpty {
                dismiss()
            } else if index >= items.count {
                index = items.count - 1
            }
        } catch {
            toast.show("删除失败：" + YangAPI.friendly(error))
            YangAPI.diag("album_delete_failed",
                         YangAPI.friendly(error))
        }
    }
}

private struct AlbumPageView: View {
    var item: AlbumItem
    var active: Bool
    /// Selected ±1: only these load (5.2 — every page in
    /// the TabView used to fetch its original).
    var nearby: Bool = true

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var failed = false

    var body: some View {
        Group {
            if item.isVideo {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    ProgressView().tint(.white)
                }
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(zoomGesture)
                    .simultaneousGesture(panGesture)
                    .onTapGesture(count: 2) {
                        withAnimation(YangMotion.quick) {
                            if scale > 1 {
                                scale = 1
                                lastScale = 1
                                offset = .zero
                                lastOffset = .zero
                            } else {
                                scale = 2.5
                                lastScale = 2.5
                            }
                        }
                    }
            } else if failed {
                Button {
                    failed = false
                    Task { await load() }
                } label: {
                    VStack(spacing: 8) {
                        Text("图片加载失败")
                        Text("点按重试")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .foregroundStyle(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: nearby) {
            if nearby { await load() }
        }
        .onChange(of: active) { isActive in
            if item.isVideo {
                if isActive { player?.play() } else { player?.pause() }
            }
            if !isActive {
                scale = 1
                lastScale = 1
                offset = .zero
                lastOffset = .zero
            }
        }
        .onDisappear { player?.pause() }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(5, max(1, lastScale * value))
            }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1 {
                    offset = .zero
                    lastOffset = .zero
                }
            }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height
                        + value.translation.height)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private func load() async {
        if item.isVideo {
            guard player == nil else { return }
            let url = YangAPI.url(
                "/tools/drive/api/stream?id=\(item.id)")
            let asset = AVURLAsset(
                url: url,
                options: ["AVURLAssetHTTPHeaderFieldsKey":
                            ["Authorization": "Bearer "
                                + (YangAPI.deviceToken ?? "")]])
            player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            if active { player?.play() }
            return
        }
        guard image == nil else { return }
        // Show the cached thumbnail instantly, swap in the
        // original when it lands.
        image = await AlbumThumbCache.image(for: item)
        if let data = try? await YangAPI.data(YangAPI.request(
            "/tools/drive/api/download?id=\(item.id)&inline=1")),
           let original = await Task.detached(
               priority: .userInitiated, operation: {
                   YangImageCache.downsample(data, maxPixel: 2048)
               }).value {
            image = original
        } else if image == nil {
            failed = true
            YangAPI.diag("album_image_failed", item.name)
        }
    }
}

/// 本机 tab: this iPhone's own photo library, same date grid.
/// A check badge marks assets already backed up to the cloud.
private struct LocalAlbumView: View {
    var toast: ToastCenter
    @ObservedObject private var manager = PhotoBackupManager.shared
    @State private var assets: [PHAsset] = []
    @State private var viewerIndex: Int?

    var body: some View {
        Group {
            if !manager.authorized {
                VStack(spacing: 12) {
                    Spacer()
                    Text("开启相册权限后，这里显示本机照片")
                        .foregroundStyle(YangTheme.secondary)
                    Button("开启相册权限") {
                        Task {
                            await manager.requestAndBackup()
                            load()
                        }
                    }
                    .yangGlassButton(prominent: true)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        Text("本机共 \(assets.count) 项 · 已备份 \(manager.backed) 张")
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                        ForEach(sections, id: \.title) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(YangTheme.secondary)
                                    .padding(.leading, 4)
                                LazyVGrid(
                                    columns: [GridItem(
                                        .adaptive(minimum: 76, maximum: 110),
                                        spacing: 6)],
                                    spacing: 6) {
                                    ForEach(section.assets,
                                            id: \.localIdentifier) {
                                        asset in
                                        LocalCell(
                                            asset: asset,
                                            backed: manager.isBacked(
                                                asset.localIdentifier))
                                            .onTapGesture {
                                                viewerIndex = assets
                                                    .firstIndex {
                                                        $0.localIdentifier
                                                            == asset
                                                                .localIdentifier
                                                    }
                                            }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, YangLayout.margin)
                    .padding(.bottom, 90)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                }
                .refreshable {
                    await manager.refresh()
                    load()
                }
            }
        }
        .task {
            await manager.refresh()
            load()
        }
        .fullScreenCover(item: Binding(
            get: { viewerIndex.map { LocalStart(index: $0) } },
            set: { viewerIndex = $0?.index })) { start in
            LocalViewer(assets: assets, start: start.index)
        }
    }

    private struct LocalStart: Identifiable {
        var index: Int
        var id: Int { index }
    }

    private struct Section {
        var title: String
        var assets: [PHAsset]
    }

    private var sections: [Section] {
        var result: [Section] = []
        for asset in assets {
            let title = AlbumView.dayTitle(
                asset.creationDate ?? Date())
            if result.last?.title == title {
                result[result.count - 1].assets.append(asset)
            } else {
                result.append(Section(title: title, assets: [asset]))
            }
        }
        return result
    }

    private func load() {
        guard manager.authorized else { return }
        let options = PHFetchOptions()
        options.sortDescriptors = [
            NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: options)
        var fetched: [PHAsset] = []
        fetched.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            if asset.mediaType == .image
                || asset.mediaType == .video {
                fetched.append(asset)
            }
        }
        assets = fetched
    }
}

private struct LocalCell: View {
    var asset: PHAsset
    var backed: Bool
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
        ZStack(alignment: .bottomLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                YangTheme.aurora.opacity(0.5)
            }
            HStack(spacing: 4) {
                if asset.mediaType == .video {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(.black.opacity(0.35), in: Circle())
                }
                if backed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(YangTheme.onAccent, YangTheme.accent)
                }
            }
            .padding(5)
        }
            }
        .clipShape(RoundedRectangle(
            cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(
            cornerRadius: 12, style: .continuous))
        .task(id: asset.localIdentifier) {
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .opportunistic
            // Opportunistic delivery calls back twice
            // (degraded + final); resuming a checked
            // continuation twice crashes -- that was the
            // 本机相册闪退. Resume once, keep final update.
            var resumed = false
            image = await withCheckedContinuation { continuation in
                PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: CGSize(width: 360, height: 360),
                    contentMode: .aspectFill, options: options) {
                        result, info in
                        let degraded = (info?[
                            PHImageResultIsDegradedKey]
                            as? Bool) == true
                        if degraded {
                            if let result {
                                Task { @MainActor in
                                    if image == nil { image = result }
                                }
                            }
                            return
                        }
                        if !resumed {
                            resumed = true
                            continuation.resume(returning: result)
                        }
                    }
            }
        }
    }
}

private struct LocalViewer: View {
    var assets: [PHAsset]
    var start: Int
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int

    init(assets: [PHAsset], start: Int) {
        self.assets = assets
        self.start = start
        _index = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(assets.enumerated()),
                        id: \.element.localIdentifier) { offset, asset in
                    LocalPage(asset: asset, active: offset == index,
                              nearby: abs(offset - index) <= 1)
                        .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.16),
                                        in: Circle())
                    }
                    .accessibilityLabel("关闭")
                    Spacer()
                    Text("\(index + 1) / \(assets.count)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }
}

private struct LocalPage: View {
    var asset: PHAsset
    var active: Bool
    var nearby: Bool = true
    @State private var image: UIImage?
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if asset.mediaType == .video {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    ProgressView().tint(.white)
                }
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: nearby) {
            if nearby { await load() }
        }
        .onChange(of: active) { isActive in
            if isActive { player?.play() } else { player?.pause() }
        }
        .onDisappear { player?.pause() }
    }

    private func load() async {
        if asset.mediaType == .video {
            guard player == nil else { return }
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            let item: AVPlayerItem? = await withCheckedContinuation {
                continuation in
                PHImageManager.default().requestPlayerItem(
                    forVideo: asset, options: options) { item, _ in
                    continuation.resume(returning: item)
                }
            }
            if let item {
                player = AVPlayer(playerItem: item)
                if active { player?.play() }
            }
            return
        }
        guard image == nil else { return }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        image = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset,
                // Screen-sized, not the full original:
                // a 48MP decode per page is pure hitch.
                targetSize: CGSize(width: 2048, height: 2048),
                contentMode: .aspectFit, options: options) {
                    result, _ in
                    continuation.resume(returning: result)
                }
        }
    }
}
