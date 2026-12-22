import AVKit
import PDFKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import QuickLook
import Security

/// Native personal drive over /tools/drive/api/ (iOS owner token):
/// folders, search, chunked upload, preview (image / video / audio
/// / PDF / text / office text / archive list), download, share and
/// direct links, recycle bin, encryption.
struct DriveView: View {
    /// Inside 云空间 the merged page owns the header (and
    /// the settings gear); the drive keeps only its slim
    /// action row (upload / layout / sort) so no feature is
    /// lost in the merge, and embedded shows no root back.
    /// Standalone (full app) keeps onBack; a standalone
    /// single gets the gear instead. onOpenSettings sits
    /// before onBack so the existing
    /// DriveView(embedded: true) { onBack() } trailing
    /// closure in CloudView still binds to onBack.
    var embedded = false
    var onOpenSettings: () -> Void = {}
    var onBack: (() -> Void)? = nil

    @StateObject private var toast = ToastCenter()
    @State private var unlocked: Bool?
    @State private var items: [DriveItem] = []
    @State private var crumbs: [Crumb] = [Crumb(id: "root", name: "全部文件")]
    @State private var trash = false
    @State private var search = ""
    @State private var statsText = ""
    @State private var sort = "name-asc"
    @State private var loading = false
    @State private var loadFailed = false
    @State private var loadGeneration = 0
    @State private var purgeIDs: [String]?
    @State private var confirmEmptyTrash = false
    @State private var selecting = false
    @State private var selected: Set<String> = []
    /// Upload queue lives in a shared ObservableObject, NOT in
    /// view @State: the picker callback arrives through a UIKit
    /// delegate closure that captured this view struct, and
    /// @State writes through that stale copy could land in
    /// storage the live view no longer renders (picked files
    /// vanished with no toast, no row, no request). A reference
    /// type survives struct copies and route changes.
    @ObservedObject private var uploadCenter =
        DriveUploadCenter.shared
    private var uploads: [UploadState] {
        get { uploadCenter.uploads }
        nonmutating set { uploadCenter.uploads = newValue }
    }
    private var uploadRunning: Bool {
        get { uploadCenter.running }
        nonmutating set { uploadCenter.running = newValue }
    }
    private var uploadBackgroundTask:
        UIBackgroundTaskIdentifier {
        get { uploadCenter.backgroundTask }
        nonmutating set { uploadCenter.backgroundTask = newValue }
    }
    @State private var sheet: Sheet?
    @State private var prompt: Prompt?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showUploads = false
    /// Top + opens one big-button upload sheet (no Menu:
    /// menus lagged and the targets were unclear). The chosen
    /// action runs in the sheet's onDismiss so the picker
    /// presents immediately after, never racing dismissal.
    @State private var showAddSheet = false
    @State private var pendingAdd: AddAction?
    @State private var pressedAdd: AddAction?
    @State private var showUploadLink = false
    /// 横向列表 / 纵向网格排版，记住选择。
    @AppStorage("yang-drive-grid") private var gridLayout = false
    @State private var searchTask: Task<Void, Never>?

    private enum AddAction: String {
        case photos, files, folder, uploadLink, newFolder, shares, trash
    }
    @Namespace private var glassNamespace

    struct Crumb: Identifiable, Equatable {
        var id: String
        var name: String
    }

    struct UploadState: Identifiable {
        enum Status { case queued, uploading, failed, done }
        var id = UUID()
        var name: String
        var fileURL: URL?
        var parent: String = "root"
        var size: Int64 = 0
        var sent: Int64 = 0
        var speed: Double = 0 // bytes per second, smoothed
        var status: Status = .queued
        var error: String?
        var uploadID: String?
        var deleteAfter = false
        /// Security scope started at pick time and held until
        /// the upload finishes/fails; releasing it right after
        /// picking made later reads fail silently on some
        /// Files-provider items.
        var scopedHeld = false
        var note: String?
        var progress: Double {
            size > 0 ? min(1, Double(sent) / Double(size)) : 0
        }
        var failed: Bool { status == .failed }
    }

    private enum Sheet: Identifiable {
        case preview(DriveItem)
        case share([DriveItem])
        case sharesList
        case moveCopy(action: String, items: [DriveItem])
        var id: String {
            switch self {
            case .preview(let item): return "preview-" + item.id
            case .share(let items):
                return "share-" + items.map(\.id).joined(separator: ",")
            case .sharesList: return "shares"
            case .moveCopy(let action, let items):
                return action + items.map(\.id).joined(separator: ",")
            }
        }
    }

    enum Prompt: Identifiable {
        case newFolder
        case rename(DriveItem)
        case encrypt(DriveItem)
        case decrypt(DriveItem, inplace: Bool)
        var id: String {
            switch self {
            case .newFolder: return "folder"
            case .rename(let item): return "rename-" + item.id
            case .encrypt(let item): return "encrypt-" + item.id
            case .decrypt(let item, let inplace):
                return "decrypt-\(item.id)-\(inplace)"
            }
        }
        var title: String {
            switch self {
            case .newFolder: return "新建文件夹"
            case .rename: return "重命名"
            case .encrypt: return "加密文件"
            case .decrypt(_, let inplace):
                return inplace ? "解密文件" : "输入密码预览"
            }
        }
        var field: String {
            switch self {
            case .newFolder: return "文件夹名称"
            case .rename: return "新名称"
            case .encrypt, .decrypt: return "密码（至少 4 位）"
            }
        }
        var secure: Bool {
            switch self {
            case .encrypt, .decrypt: return true
            default: return false
            }
        }
    }

    private var parent: String { crumbs.last?.id ?? "root" }

    private var sortedItems: [DriveItem] {
        let parts = sort.split(separator: "-")
        let key = parts.first.map(String.init) ?? "name"
        let ascending = parts.last.map(String.init) != "desc"
        return items.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            let result: Bool
            switch key {
            case "size": result = (a.size ?? 0) < (b.size ?? 0)
            case "mtime": result = (a.mtime ?? 0) < (b.mtime ?? 0)
            default:
                result = a.name.localizedCompare(b.name)
                    == .orderedAscending
            }
            return ascending ? result : !result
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

    private var headerBack: (() -> Void)? {
        trash ? { exitTrash() } : onBack
    }

    private func exitTrash() {
        trash = false
        selecting = false
        selected = []
        Task { await load() }
    }

    @ViewBuilder
    private var headerButtons: some View {
    if unlocked == true {
        YangGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    YangAPI.haptic()
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17,
                                      weight: .semibold))
                        .foregroundStyle(YangTheme.text)
                        .frame(width: 38, height: 38)
                        .glassCapsule(
                            tint: YangTheme.accent
                                .opacity(0.16))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上传")
                .yangGlassID("add", in: glassNamespace)
                Button {
                    YangAPI.haptic()
                    withAnimation(YangMotion.spring) {
                        gridLayout.toggle()
                    }
                } label: {
                    Image(systemName: gridLayout
                          ? "list.bullet"
                          : "square.grid.2x2")
                        .font(.system(size: 14,
                                      weight: .medium))
                        .foregroundStyle(YangTheme.text)
                        .frame(width: 38, height: 38)
                        .glassCapsule()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(gridLayout
                                    ? "切换列表排版"
                                    : "切换网格排版")
                .yangGlassID("layout", in: glassNamespace)
                Menu {
                    Picker("排序", selection: $sort) {
                        Text("名称 ↑").tag("name-asc")
                        Text("名称 ↓").tag("name-desc")
                        Text("大小 ↑").tag("size-asc")
                        Text("大小 ↓").tag("size-desc")
                        Text("时间 ↑").tag("mtime-asc")
                        Text("时间 ↓").tag("mtime-desc")
                    }
                    Divider()
                    Button(selecting ? "取消选择" : "多选") {
                        selecting.toggle()
                        selected = []
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(YangTheme.text)
                        .frame(width: 38, height: 38)
                        .glassCapsule()
                }
                .accessibilityLabel("排序与选择")
                .yangGlassID("sort", in: glassNamespace)
            }
        }
    }
    }

    var body: some View {
        VStack(spacing: 0) {
            if embedded && trash {
                HStack(spacing: 8) {
                    // Internal return: trash -> file list.
                    // Not a root back (云空间 owns that).
                    Button {
                        YangAPI.haptic()
                        exitTrash()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14,
                                          weight: .semibold))
                            .foregroundStyle(YangTheme.text)
                            .frame(width: 38, height: 38)
                            .glassCapsule()
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回全部文件")
                    Label("回收站", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(YangTheme.text)
                    Spacer(minLength: 0)
                    headerButtons
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.bottom, 10)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            } else if !embedded {
                NativePageHeader(
                    title: trash ? "回收站" : "网盘",
                    // In trash, back returns to the file
                    // list first; only at the root does it
                    // leave the page (full app), and a
                    // standalone single root has no back.
                    onBack: headerBack) {
                    HStack(spacing: 8) {
                        headerButtons
                        settingsButton
                    }
                }
            }
            Group {
                if unlocked == nil {
                    Spacer()
                    ProgressView().tint(YangTheme.secondary)
                    Spacer()
                } else if unlocked == false {
                    AuthGateView(title: "网盘") {
                        unlocked = true
                        Task { await load() }
                    }
                } else {
                    content
                }
            }
        }
        // Embedded in 云空间 the parent owns the backdrop;
        // a second gradient here made a visible band under
        // the segment/search row.
        .background { if !embedded { YangBackground() } }
        .toastOverlay(toast)
        .task {
            guard unlocked == nil else { return }
            let ok = await YangAPI.ensureSession()
            unlocked = ok
            if ok { await load() }
        }
        .sheet(isPresented: $showUploadLink) {
            UploadLinkSheet(parent: parent, toast: toast)
                .yangThemeScheme()
        }
        .sheet(isPresented: $showAddSheet,
               onDismiss: { runPendingAdd() }) {
            addSheet.yangThemeScheme()
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems,
                      maxSelectionCount: 20)
        .onChange(of: photoItems) { picked in
            guard !picked.isEmpty else { return }
            photoItems = []
            enqueuePhotos(picked)
        }
        .sheet(item: $sheet) { sheet in
            Group {
            switch sheet {
            case .preview(let item):
                DrivePreview(item: item, toast: toast) {
                    Task { await load() }
                }
            case .share(let shareItems):
                DriveShareSheet(items: shareItems, toast: toast)
            case .sharesList:
                DriveSharesList(toast: toast)
            case .moveCopy(let action, let moveItems):
                FolderPicker(title: action == "move" ? "移动到" : "复制到") {
                    dest in
                    Task {
                        await post(action,
                                   body: ["ids": moveItems.map(\.id),
                                          "dest": dest],
                                   success: action == "move"
                                       ? "已移动" : "已复制")
                    }
                }
            }
            }
            .yangThemeScheme()
        }
        .alert(prompt?.title ?? "",
               isPresented: Binding(
                get: { prompt != nil },
                set: { if !$0 { prompt = nil } }),
               presenting: prompt) { current in
            PromptFields(prompt: current) { value in
                Task { await handlePrompt(current, value: value) }
            }
            .id(current.id)
        }
        // Irreversible deletes confirm first; moving to the
        // recycle bin (reversible) does not. One dialog for
        // both: stacked alert modifiers on the
        // same view can shadow each other in SwiftUI.
        .alert(
            confirmEmptyTrash ? "清空回收站？" : "彻底删除？",
            isPresented: Binding(
                get: { purgeIDs != nil || confirmEmptyTrash },
                set: {
                    if !$0 {
                        purgeIDs = nil
                        confirmEmptyTrash = false
                    }
                })) {
            if confirmEmptyTrash {
                Button("清空", role: .destructive) {
                    confirmEmptyTrash = false
                    Task {
                        await post("empty-trash", body: [:],
                                   success: "回收站已清空")
                    }
                }
            } else {
                Button("彻底删除", role: .destructive) {
                    let ids = purgeIDs ?? []
                    purgeIDs = nil
                    Task {
                        await post("purge", body: ["ids": ids],
                                   success: "已彻底删除")
                        selecting = false
                        selected = []
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(confirmEmptyTrash
                 ? "回收站里的文件将无法恢复。"
                 : "删除后无法恢复。")
        }
    }

    /// One compact capsule; tap opens the upload record.
    private var uploadCapsule: some View {
        let done = uploads.filter { $0.status == .done }.count
        let failed = uploads.filter { $0.status == .failed }.count
        return Button { showUploads = true } label: {
            HStack(spacing: 7) {
                Image(systemName: failed > 0
                      ? "exclamationmark.circle" : "arrow.up.circle")
                Text(failed > 0 ? "上传失败 \(failed) 个，点开重试"
                     : done == uploads.count
                        ? "上传完成 \(done) 个"
                        : "正在上传 \(done)/\(uploads.count)")
                    .font(.caption.weight(.semibold))
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(failed > 0 ? .red : YangTheme.text)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .glassCapsule()
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, YangLayout.margin)
        .padding(.bottom, 12)
        .sheet(isPresented: $showUploads) {
            NavigationStack {
                ScrollView { uploadsCard.padding(.top, 12) }
                    .navigationTitle("上传记录")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .yangThemeScheme()
        }
    }

    private var uploadsCard: some View {
        let totalBytes = uploads.reduce(Int64(0)) { $0 + $1.size }
        let sentBytes = uploads.reduce(Int64(0)) {
            $0 + ($1.status == .done ? $1.size : $1.sent)
        }
        let doneCount = uploads.filter { $0.status == .done }.count
        let overall = totalBytes > 0
            ? Double(sentBytes) / Double(totalBytes) : 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("上传 \(doneCount)/\(uploads.count) 个文件")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.text)
                Spacer()
                Text("\(Self.sizeText(Double(sentBytes))) / "
                     + "\(Self.sizeText(Double(totalBytes)))"
                     + " · \(Int(overall * 100))%")
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: overall)
                .tint(YangTheme.accent)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(uploads) { upload in
                        uploadRow(upload)
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(14)
        .glassCard(radius: YangLayout.radiusCard)
        .padding(.horizontal, YangLayout.margin)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func uploadRow(_ upload: UploadState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(upload.name)
                    .font(.caption)
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                Spacer()
                switch upload.status {
                case .queued:
                    Text(upload.note ?? "排队中").font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                case .uploading:
                    Text(upload.note
                         ?? "\(Int(upload.progress * 100))%")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                        .monospacedDigit()
                case .done:
                    Text("已完成").font(.caption)
                        .foregroundStyle(YangTheme.accent)
                case .failed:
                    Button("重试") { retryUpload(upload.id) }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.accent)
                    Button("移除") { removeUpload(upload.id) }
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            if upload.status == .uploading {
                ProgressView(value: upload.progress)
                    .tint(YangTheme.accent)
                Text(uploadDetail(upload))
                    .font(.caption2)
                    .foregroundStyle(YangTheme.secondary)
                    .monospacedDigit()
            } else if upload.status == .failed {
                Text(upload.error ?? "上传失败")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else if upload.size > 0 {
                Text(Self.sizeText(Double(upload.size)))
                    .font(.caption2)
                    .foregroundStyle(YangTheme.secondary)
            }
        }
    }

    private func uploadDetail(_ upload: UploadState) -> String {
        var text = "\(Self.sizeText(Double(upload.sent))) / "
            + Self.sizeText(Double(upload.size))
        if upload.speed > 0 {
            text += " · \(Self.sizeText(upload.speed))/s"
            let remain = Double(upload.size - upload.sent)
                / upload.speed
            if remain.isFinite, remain > 1 {
                text += remain < 60
                    ? " · 约 \(Int(remain)) 秒"
                    : " · 约 \(Int(remain / 60)) 分钟"
            }
        }
        return text
    }

    // MARK: - Content

    private var content: some View {
        VStack(spacing: 0) {
            if !trash {
                // One row (2026-12-18): search on the left,
                // upload / layout / sort buttons on the right.
                HStack(spacing: 8) {
                  HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(YangTheme.secondary)
                    TextField("搜索文件", text: $search)
                        .submitLabel(.search)
                        .onSubmit { Task { await load() } }
                        .onChange(of: search) { _ in
                            // Debounced live search: no need
                            // to hit the keyboard search key.
                            searchTask?.cancel()
                            searchTask = Task {
                                try? await Task.sleep(
                                    nanoseconds: 350_000_000)
                                guard !Task.isCancelled else { return }
                                await load()
                            }
                        }
                    if !search.isEmpty {
                        Button {
                            search = ""
                            Task { await load() }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(YangTheme.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                  }
                  .padding(.horizontal, 16)
                  .padding(.vertical, 11)
                  .glassCapsule(interactive: false)
                  if embedded { headerButtons }
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.bottom, statsText.isEmpty ? 12 : 6)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
                // Capacity lives at the top of the file
                // page (blueprint 云空间主页： 顶部只留容量
                // 与上传状态）, small text under the search
                // row; unloaded/failed stats take no space.
                if !statsText.isEmpty {
                    Text(statsText)
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                        .padding(.horizontal, YangLayout.margin)
                        .frame(maxWidth: 900, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 10)
                }
            }

            if !trash && search.isEmpty && crumbs.count > 1 {
                ScrollView(.horizontal) {
                    YangGlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(Array(crumbs.enumerated()),
                                    id: \.element.id) { index, crumb in
                                let current = index == crumbs.count - 1
                                Button(crumb.name) {
                                    crumbs = Array(
                                        crumbs.prefix(index + 1))
                                    Task { await load() }
                                }
                                .font(.subheadline.weight(
                                    current ? .semibold : .regular))
                                .foregroundStyle(
                                    current ? YangTheme.text
                                        : YangTheme.accent)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .glassCapsule(
                                    tint: current
                                        ? YangTheme.accent.opacity(0.14)
                                        : nil)
                                .buttonStyle(.plain)
                                .yangGlassID("crumb-" + crumb.id,
                                             in: glassNamespace)
                            }
                        }
                        .padding(.horizontal, YangLayout.margin)
                        .animation(YangMotion.spring, value: crumbs)
                    }
                }
                .scrollIndicators(.hidden)
                .padding(.bottom, 10)
            }

            if !uploads.isEmpty {
                uploadCapsule
            }

            ScrollView {
                LazyVStack(spacing: YangLayout.gap) {
                    // Sorted once per evaluation (5.2): the
                    // computed property re-sorted on every
                    // reference below (5+ times per body).
                    let sorted = sortedItems
                    if sorted.isEmpty && !loading {
                        VStack(spacing: 12) {
                            Image(systemName: trash ? "trash" : "folder")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(YangTheme.accent)
                            Text(loadFailed
                                 ? "读取失败，下拉重试"
                                 : trash ? "回收站是空的"
                                 : search.isEmpty
                                    ? "暂无文件"
                                    : "没有找到文件")
                                .foregroundStyle(YangTheme.secondary)
                            if loadFailed {
                                Button("重试") {
                                    Task { await load() }
                                }
                                .font(.subheadline.weight(.semibold))
                                .yangGlassButton(prominent: true)
                            } else if !trash && search.isEmpty {
                                Button("上传文件") {
                                    YangAPI.haptic()
                                    showAddSheet = true
                                }
                                .font(.subheadline.weight(.semibold))
                                .yangGlassButton(prominent: true)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                    }
                    if !sorted.isEmpty && gridLayout {
                        LazyVGrid(columns: [
                            GridItem(.adaptive(minimum: 104),
                                     spacing: 12),
                        ], spacing: 12) {
                            ForEach(sorted) { item in
                                itemGridCell(item)
                            }
                        }
                    } else if !sorted.isEmpty {
                        // One grouped card, hairlines between
                        // files — a card per file was a wall of
                        // boxes (same fix as notifications).
                        LazyVStack(spacing: 0) {
                            ForEach(Array(sorted.enumerated()),
                                    id: \.element.id) { index, item in
                                itemRow(item)
                                if index < sorted.count - 1 {
                                    YangRowDivider(inset: 60)
                                }
                            }
                        }
                        .yangGroupedCard()
                    }
                    if trash && !items.isEmpty {
                        Button("清空回收站", role: .destructive) {
                            confirmEmptyTrash = true
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .glassCapsule(tint: Color.red.opacity(0.14))
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                    }
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.bottom, 32)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await load() }

            if selecting && !selected.isEmpty {
                batchBar
            }
        }
        .animation(YangMotion.spring,
                   value: selecting && !selected.isEmpty)
    }

    private var batchBar: some View {
        YangGlassContainer(spacing: 10) {
            HStack(spacing: 10) {
                Text("已选 \(selected.count) 项")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .glassCapsule(interactive: false)
                    .yangGlassID("batch-count", in: glassNamespace)
                Spacer(minLength: 0)
                if trash {
                    batchButton("恢复") {
                        Task {
                            await post("restore",
                                       body: ["ids": Array(selected)],
                                       success: "已恢复")
                            selecting = false
                            selected = []
                        }
                    }
                    batchButton("彻底删除") {
                        purgeIDs = Array(selected)
                    }
                } else {
                    batchButton("移动") {
                        sheet = .moveCopy(action: "move",
                                          items: selectedItems)
                    }
                    batchButton("分享") {
                        sheet = .share(selectedItems)
                    }
                    batchButton("删除") {
                        Task {
                            await post("delete",
                                       body: ["ids": Array(selected)],
                                       success: "已移到回收站")
                            selecting = false
                            selected = []
                        }
                    }
                }
            }
        }
        .padding(.horizontal, YangLayout.margin)
        .padding(.bottom, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var selectedItems: [DriveItem] {
        items.filter { selected.contains($0.id) }
    }

    private func batchButton(_ title: String,
                             action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(title.contains("删除") ? .red
                             : YangTheme.accent)
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .glassCapsule(tint: title.contains("删除")
                          ? Color.red.opacity(0.14) : nil)
            .buttonStyle(.plain)
            .yangGlassID("batch-" + title, in: glassNamespace)
    }

    private func itemGridCell(_ item: DriveItem) -> some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                DriveThumb(item: item, large: true)
                if selecting {
                    Image(systemName: selected.contains(item.id)
                          ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(selected.contains(item.id)
                                         ? YangTheme.accent
                                         : YangTheme.secondary)
                        .background(Circle().fill(.white.opacity(0.85)))
                }
            }
            Text(item.name + (item.encrypted == true ? " 🔒" : ""))
                .font(.caption.weight(.medium))
                .foregroundStyle(YangTheme.text)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(item.isFolder ? "文件夹"
                 : Self.sizeText(item.size ?? 0))
                .font(.caption2)
                .foregroundStyle(YangTheme.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .glassCard(radius: YangLayout.radiusRow,
                   tint: selected.contains(item.id)
                       ? YangTheme.accent.opacity(0.14) : nil)
        .contentShape(RoundedRectangle(
            cornerRadius: YangLayout.radiusRow))
        .onTapGesture { open(item) }
        .contextMenu { itemMenu(item) }
    }

    private func itemRow(_ item: DriveItem) -> some View {
        HStack(spacing: 12) {
            if selecting {
                Image(systemName: selected.contains(item.id)
                      ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21))
                    .foregroundStyle(selected.contains(item.id)
                                     ? YangTheme.accent
                                     : YangTheme.secondary)
            }
            DriveThumb(item: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name + (item.encrypted == true ? " 🔒" : ""))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                Text(item.isFolder ? "文件夹"
                     : "\(Self.sizeText(item.size ?? 0)) · "
                        + Self.dateText(item.mtime ?? 0))
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
            }
            Spacer()
            if !selecting {
                Menu {
                    itemMenu(item)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(YangTheme.secondary)
                        .frame(width: 34, height: 34)
                        .glassCapsule()
                }
                .accessibilityLabel("更多操作")
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected.contains(item.id)
                      ? YangTheme.accent.opacity(0.14)
                      : Color.clear)
                .padding(.horizontal, -8))
        .contentShape(Rectangle())
        .onTapGesture { open(item) }
        .contextMenu { itemMenu(item) }
    }

    @ViewBuilder
    private func itemMenu(_ item: DriveItem) -> some View {
        if trash {
            Button("多选") {
                selecting = true
                selected = [item.id]
                YangAPI.haptic()
            }
            Button("恢复") {
                Task {
                    await post("restore", body: ["ids": [item.id]],
                               success: "已恢复")
                }
            }
            Button("彻底删除", role: .destructive) {
                purgeIDs = [item.id]
            }
        } else {
            // No 预览/下载 here: tapping the file does that.
            Button("多选") {
                selecting = true
                selected = [item.id]
                YangAPI.haptic()
            }
            Button("重命名") { prompt = .rename(item) }
            Button("移动") {
                sheet = .moveCopy(action: "move", items: [item])
            }
            Button("复制") {
                sheet = .moveCopy(action: "copy", items: [item])
            }
            Button("分享链接") { sheet = .share([item]) }
            if !item.isFolder {
                if item.directToken?.isEmpty == false {
                    Button("复制直链") { copyDirect(item) }
                    Button("撤销直链") {
                        Task {
                            await post("direct/revoke",
                                       body: ["id": item.id],
                                       success: "直链已撤销")
                        }
                    }
                } else {
                    Button("生成直链") {
                        Task { await makeDirect(item) }
                    }
                }
                if item.encrypted == true {
                    Button("面容解密") {
                        Task { await faceDecrypt(item, inplace: true) }
                    }
                } else {
                    Button("面容加密") {
                        Task { await faceEncrypt(item) }
                    }
                }
            }
            Divider()
            Button("移到回收站", role: .destructive) {
                Task {
                    await post("delete", body: ["ids": [item.id]],
                               success: "已移到回收站")
                }
            }
        }
    }

    private func open(_ item: DriveItem) {
        if selecting {
            if selected.contains(item.id) {
                selected.remove(item.id)
            } else {
                selected.insert(item.id)
            }
            return
        }
        if trash { return }
        YangAPI.haptic()
        if item.isFolder {
            search = ""
            crumbs.append(Crumb(id: item.id, name: item.name))
            Task { await load() }
        } else if item.encrypted == true {
            Task { await faceDecrypt(item, inplace: false) }
        } else {
            sheet = .preview(item)
        }
    }

    // MARK: - Data

    private func load() async {
        loading = true
        loadGeneration += 1
        let generation = loadGeneration
        defer {
            if generation == loadGeneration { loading = false }
        }
        let query: String
        if trash {
            query = "?trash=1"
        } else if !search.trimmingCharacters(
            in: .whitespaces).isEmpty {
            let text = search.trimmingCharacters(
                in: .whitespaces)
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+")
            query = "?q=" + (text.addingPercentEncoding(
                withAllowedCharacters: allowed) ?? text)
        } else {
            query = "?parent=" + parent
        }
        // Stats in parallel: a slow list must not delay them,
        // and vice versa (they used to run back to back, so a
        // list timeout + stats success looked contradictory).
        async let statsObject = try? await YangAPI.json(
            "/tools/drive/api/stats")
        struct Payload: Decodable { var items: [DriveItem]? }
        var lastError: Error?
        for attempt in 0..<2 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
            do {
                let payload = try await YangAPI.decode(
                    Payload.self, "/tools/drive/api/list" + query)
                guard generation == loadGeneration else { return }
                loadFailed = false
                items = payload.items ?? []
                lastError = nil
                break
            } catch {
                lastError = error
                // Only transport failures retry; auth/decode
                // will fail identically the second time.
                if error is DecodingError { break }
                if let api = error as? YangAPI.APIError,
                   api.status > 0 { break }
            }
        }
        if let lastError, generation == loadGeneration,
           !(lastError is CancellationError),
           (lastError as? URLError)?.code != .cancelled {
            // Keep whatever is already on screen; only an empty
            // list shows the failure placeholder.
            loadFailed = items.isEmpty
            toast.show(Self.loadErrorText(lastError))
            YangAPI.diag("drive_load_failed",
                         YangAPI.friendly(lastError))
        }
        if let stats = await statsObject {
            let used = (stats["drive_used"] as? NSNumber)?.doubleValue ?? 0
            let free = (stats["disk_free"] as? NSNumber)?.doubleValue ?? 0
            let total = (stats["disk_total"] as? NSNumber)?.doubleValue ?? 0
            let files = (stats["files"] as? NSNumber)?.intValue ?? 0
            let folders = (stats["folders"] as? NSNumber)?.intValue ?? 0
            // A malformed stats payload shows nothing at
            // the top instead of a row of zeroes.
            statsText = total > 0
                ? "网盘已用 \(Self.sizeText(used)) · 磁盘可用 "
                    + "\(Self.sizeText(free)) / 共 "
                    + "\(Self.sizeText(total))"
                    + " · \(files) 个文件 · \(folders) 个文件夹"
                : ""
        }
    }

    static func loadErrorText(_ error: Error) -> String {
        if let api = error as? YangAPI.APIError {
            if api.status == 401 {
                return "配对已失效，重新进入网盘验证"
            }
            return "读取失败：\(api.message)"
        }
        if let urlError = error as? URLError,
           urlError.code == .timedOut {
            return "读取超时，网络慢，下拉重试"
        }
        // Human words only: never raw codes or English
        // localizedDescription in front of the owner.
        return "读取失败：" + YangAPI.friendly(error)
            + "，下拉重试"
    }

    @discardableResult
    private func post(_ action: String, body: [String: Any],
                      success: String?) async -> [String: Any]? {
        do {
            let object = try await YangAPI.json(
                "/tools/drive/api/" + action, method: "POST", body: body)
            if let success { toast.show(success) }
            await load()
            return object
        } catch {
            toast.show(YangAPI.friendly(error))
            YangAPI.diag("drive_action_failed",
                         action + " " + YangAPI.friendly(error))
            return nil
        }
    }

    /// Encryption is Face ID only (no password): the key
    /// lives in the Keychain behind biometry; without a
    /// matched face the feature is unavailable.
    private func faceKey() async -> String? {
        guard YangAPI.faceLoginEnabled, YangAPI.faceMatched else {
            toast.show(YangFlavor.current.isFull
                ? "未设置面容，不能用加密。先到后台 → 安全匹配面容"
                : "这台手机还没匹配面容，暂时不能加密。先在 YANG 全功能或后台里匹配一次")
            YangAPI.diag("drive_face_crypto_unavailable")
            return nil
        }
        guard await FaceAuth.authenticate(reason: "验证面容") else {
            toast.show("面容验证未通过")
            return nil
        }
        guard let key = FaceKeyStore.key() else {
            toast.show("面容密钥读取失败")
            YangAPI.diag("drive_face_key_failed")
            return nil
        }
        return key
    }

    private func faceEncrypt(_ item: DriveItem) async {
        guard let key = await faceKey() else { return }
        await post("encrypt",
                   body: ["id": item.id, "password": key],
                   success: "已面容加密")
    }

    private func faceDecrypt(_ item: DriveItem,
                             inplace: Bool) async {
        guard let key = await faceKey() else { return }
        if inplace {
            await post("decrypt",
                       body: ["id": item.id, "password": key,
                              "inplace": true],
                       success: "已解密")
        } else {
            sheet = .preview(item.withPassword(key))
        }
    }

    private func handlePrompt(_ current: Prompt, value: String) async {
        let text = value.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            toast.show("不能为空")
            return
        }
        switch current {
        case .encrypt, .decrypt:
            guard text.count >= 4 else {
                toast.show("密码至少 4 位")
                return
            }
        default:
            break
        }
        switch current {
        case .newFolder:
            await post("folder",
                       body: ["parent": parent, "name": text],
                       success: "文件夹已创建")
        case .rename(let item):
            // Keep the extension when only the stem was edited,
            // matching the web rename.
            var name = text
            if !item.isFolder, !name.contains("."),
               let ext = item.name.split(separator: ".").last,
               item.name.contains(".") {
                name += "." + ext
            }
            await post("rename", body: ["id": item.id, "name": name],
                       success: "已重命名")
        case .encrypt(let item):
            await post("encrypt",
                       body: ["id": item.id, "password": text],
                       success: "已加密")
        case .decrypt(let item, let inplace):
            if inplace {
                await post("decrypt",
                           body: ["id": item.id, "password": text,
                                  "inplace": true],
                           success: "已解密")
            } else {
                sheet = .preview(item.withPassword(text))
            }
        }
    }

    private func download(_ item: DriveItem) async {
        toast.show("正在下载…")
        OngoingStore.shared.set(
            id: "download-" + item.id, title: "正在下载",
            detail: item.name, priority: 70, route: "drive")
        defer { OngoingStore.shared.end(id: "download-" + item.id) }
        do {
            let request = YangAPI.request(
                "/tools/drive/api/download?id=\(item.id)&inline=0")
            let (file, response) = try await YangAPI.session
                .download(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200
            else { throw YangAPI.APIError(message: "下载失败") }
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    item.name.replacingOccurrences(
                        of: "/", with: "_"))
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: file, to: destination)
            presentShare([destination])
            YangAPI.diag("drive_download_done", item.name)
        } catch {
            toast.show("下载失败：" + YangAPI.friendly(error))
            YangAPI.diag("drive_download_failed",
                         item.name + " "
                         + YangAPI.friendly(error))
        }
    }

    private func makeDirect(_ item: DriveItem) async {
        guard let object = await post("direct", body: ["id": item.id],
                                      success: nil),
              let path = object["url"] as? String else { return }
        UIPasteboard.general.string =
            YangAPI.base.absoluteString + path
        toast.show("直链已复制")
    }

    private func copyDirect(_ item: DriveItem) {
        guard let token = item.directToken else { return }
        let name = item.name.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed) ?? item.name
        UIPasteboard.general.string =
            "\(YangAPI.base.absoluteString)/d/\(token)/\(name)"
        toast.show("直链已复制")
    }


    // MARK: - Add sheet (top +, big clear buttons)

    private var addSheet: some View {
        VStack(spacing: 12) {
            Text("上传到网盘")
                .font(.headline)
                .foregroundStyle(YangTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            addButton(.photos, icon: "photo.on.rectangle",
                      title: "图片 / 视频",
                      subtitle: "从相册选择，可多选")
            addButton(.files, icon: "doc",
                      title: "文件",
                      subtitle: "从文件 App 选择，可多选")
            addButton(.folder, icon: "folder",
                      title: "文件夹",
                      subtitle: "整个文件夹递归上传")
            addButton(.uploadLink, icon: "link.badge.plus",
                      title: "生成上传链接",
                      subtitle: "别人打开链接就能往网盘传文件")
            HStack(spacing: 10) {
                smallAddButton(.newFolder, icon: "folder.badge.plus",
                               title: "新建文件夹")
                smallAddButton(.shares, icon: "link",
                               title: "分享记录")
                smallAddButton(.trash,
                               icon: trash ? "folder" : "trash",
                               title: trash ? "全部文件" : "回收站")
            }
            Spacer(minLength: 0)
        }
        .padding(YangLayout.margin)
        .background(YangBackground())
        .presentationDetents([.height(520)])
        .presentationDragIndicator(.visible)
    }

    /// One large, unmistakable target: pressed state is
    /// instant (scale + accent fill + haptic) before the
    /// sheet dismisses and the picker opens.
    private func addButton(_ action: AddAction, icon: String,
                           title: String,
                           subtitle: String) -> some View {
        Button {
            YangAPI.haptic()
            pressedAdd = action
            pendingAdd = action
            showAddSheet = false
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(YangTheme.accent)
                    .frame(width: 52, height: 52)
                    .glassCapsule(interactive: false,
                                  tint: YangTheme.accent.opacity(0.14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(YangTheme.text)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .glassCard(radius: YangLayout.radiusCard,
                       tint: pressedAdd == action
                           ? YangTheme.accent.opacity(0.22) : nil)
            .scaleEffect(pressedAdd == action ? 0.98 : 1)
            .contentShape(RoundedRectangle(
                cornerRadius: YangLayout.radiusCard))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func smallAddButton(_ action: AddAction, icon: String,
                                title: String) -> some View {
        Button {
            YangAPI.haptic()
            pressedAdd = action
            pendingAdd = action
            showAddSheet = false
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(YangTheme.text)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .glassCard(radius: YangLayout.radiusRow,
                       tint: pressedAdd == action
                           ? YangTheme.accent.opacity(0.22) : nil)
            .scaleEffect(pressedAdd == action ? 0.97 : 1)
            .contentShape(RoundedRectangle(
                cornerRadius: YangLayout.radiusRow))
        }
        .buttonStyle(.plain)
    }

    private func runPendingAdd() {
        guard let action = pendingAdd else { return }
        pendingAdd = nil
        pressedAdd = nil
        switch action {
        case .photos:
            YangAPI.diag("drive_upload_photos_tap")
            showPhotos = true
        case .files:
            presentImporter()
        case .folder:
            presentImporter(folderOnly: true)
        case .uploadLink:
            showUploadLink = true
        case .newFolder:
            prompt = .newFolder
        case .shares:
            sheet = .sharesList
        case .trash:
            trash.toggle()
            selecting = false
            selected = []
            Task { await load() }
        }
    }

    // MARK: - Upload
    //
    // Serial queue, 1 MB streaming chunks read from disk (never
    // whole-file in memory), per-chunk retry with resume via the
    // server's received-chunk list, explicit per-file + total
    // progress, failures stay listed with a retry button.

    /// Present the picker directly via UIKit: the SwiftUI
    /// sheet route sat silent for seconds after tapping
    /// 上传文件 (menu dismissal + sheet + representable).
    private func presentImporter(folderOnly: Bool = false) {
        YangAPI.haptic()
        YangAPI.diag("drive_upload_tap",
                     "parent=\(parent) folder=\(folderOnly)")
        DrivePickerPresenter.present(folderOnly: folderOnly) { urls in
            enqueueUploads(urls)
        }
    }

    private func enqueueUploads(_ urls: [URL]) {
        YangAPI.diag("drive_picker_picked",
                     "count=\(urls.count) names="
                     + urls.map(\.lastPathComponent)
                         .joined(separator: ","))
        guard !urls.isEmpty else {
            toast.show("已取消选择，未上传任何文件")
            return
        }
        // A picked folder uploads its files recursively.
        var expanded: [URL] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(
                atPath: url.path, isDirectory: &isDir),
               isDir.boolValue,
               let walker = FileManager.default.enumerator(
                   at: url, includingPropertiesForKeys: nil) {
                for case let file as URL in walker {
                    var d: ObjCBool = false
                    if FileManager.default.fileExists(
                        atPath: file.path, isDirectory: &d),
                       !d.boolValue { expanded.append(file) }
                }
                if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
            } else {
                if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
                expanded.append(url)
            }
        }
        let urls = expanded
        guard !urls.isEmpty else {
            toast.show("所选文件夹里没有可上传的文件")
            return
        }
        let destination = parent
        // Rows first, file IO after: picking must react
        // instantly even for a 282 MB zip.
        var ids: [UUID] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            let state = UploadState(
                name: url.lastPathComponent, fileURL: url,
                parent: destination, size: 0,
                scopedHeld: scoped, note: "准备中…")
            ids.append(state.id)
            uploads.append(state)
        }
        toast.show("已加入上传队列 \(urls.count) 个文件")
        Task.detached(priority: .userInitiated) {
            for (url, id) in zip(urls, ids) {
                let size = (try? FileManager.default
                    .attributesOfItem(atPath: url.path)[.size]
                    as? NSNumber)?.int64Value ?? 0
                await MainActor.run {
                    if let index = uploads.firstIndex(
                        where: { $0.id == id }) {
                        uploads[index].size = size
                        uploads[index].note = nil
                    }
                }
            }
            await MainActor.run { runUploadQueue() }
        }
    }

    private func retryUpload(_ id: UUID) {
        guard let index = uploads.firstIndex(where: { $0.id == id })
        else { return }
        if let url = uploads[index].fileURL,
           !uploads[index].scopedHeld {
            uploads[index].scopedHeld =
                url.startAccessingSecurityScopedResource()
        }
        uploads[index].status = .queued
        uploads[index].error = nil
        uploads[index].sent = 0
        uploads[index].speed = 0
        runUploadQueue()
    }

    private func removeUpload(_ id: UUID) {
        if let upload = uploads.first(where: { $0.id == id }),
           let uploadID = upload.uploadID {
            Task {
                _ = try? await YangAPI.json(
                    "/tools/drive/api/upload/cancel", method: "POST",
                    body: ["id": uploadID])
            }
        }
        if let target = uploads.first(where: { $0.id == id }),
           target.scopedHeld, let url = target.fileURL {
            url.stopAccessingSecurityScopedResource()
        }
        uploads.removeAll { $0.id == id }
    }

    private func runUploadQueue() {
        guard !uploadRunning else { return }
        uploadRunning = true
        if uploadBackgroundTask == .invalid {
            uploadBackgroundTask = UIApplication.shared
                .beginBackgroundTask(withName: "yang-drive-upload") {
                    // Expiring: chunks already sent stay on the
                    // server; retry resumes from them.
                }
        }
        Task {
            while let next = uploads.first(
                where: { $0.status == .queued }) {
                await performUpload(stateID: next.id)
            }
            uploadRunning = false
            if uploadBackgroundTask != .invalid {
                UIApplication.shared
                    .endBackgroundTask(uploadBackgroundTask)
                uploadBackgroundTask = .invalid
            }
            let failed = uploads.filter {
                $0.status == .failed }.count
            if failed == 0, !uploads.isEmpty {
                toast.show("上传完成")
            }
            await load()
        }
    }

    /// Batch photo upload: one calm flow — a single queue
    /// card with total progress, one toast at the start and
    /// one summary at the end, never per-photo popups.
    private func enqueuePhotos(_ picked: [PhotosPickerItem]) {
        YangAPI.diag("drive_upload_photos_tap",
                     "count=\(picked.count)")
        toast.show("已加入上传队列 \(picked.count) 张照片")
        let destination = parent
        Task {
            var readFailed = 0
            for (index, item) in picked.enumerated() {
                guard let data = try? await item
                        .loadTransferable(type: Data.self)
                else { readFailed += 1; continue }
                let ext = item.supportedContentTypes.first?
                    .preferredFilenameExtension ?? "jpg"
                let name = "IMG_"
                    + "\(Int(Date().timeIntervalSince1970))"
                    + "_\(index + 1).\(ext)"
                let file = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        UUID().uuidString + "." + ext)
                do { try data.write(to: file) } catch {
                    readFailed += 1; continue
                }
                uploads.append(UploadState(
                    name: name, fileURL: file,
                    parent: destination,
                    size: Int64(data.count), deleteAfter: true))
            }
            if readFailed > 0 {
                toast.show("\(readFailed) 张照片读取失败，"
                           + "其余已加入队列")
            }
            runUploadQueue()
        }
    }

    private func setUpload(_ id: UUID,
                           _ mutate: (inout UploadState) -> Void) {
        guard let index = uploads.firstIndex(where: { $0.id == id })
        else { return }
        mutate(&uploads[index])
        let upload = uploads[index]
        let ongoingID = "upload-" + id.uuidString
        switch upload.status {
        case .uploading:
            OngoingStore.shared.set(
                id: ongoingID, title: "正在上传",
                detail: upload.name, progress: upload.progress,
                priority: 70, route: "drive")
        case .failed, .done:
            OngoingStore.shared.end(id: ongoingID)
        case .queued:
            break
        }
    }

    /// One request with retries; only transport errors and 5xx
    /// retry, a 4xx (auth / blocked type) fails immediately with
    /// the server's message.
    private func uploadRequest(_ make: () -> URLRequest,
                               attempts: Int = 5) async throws -> Data {
        var lastError: Error = YangAPI.APIError(message: "上传失败")
        for attempt in 0..<attempts {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds:
                    UInt64(min(16, 1 << attempt)) * 1_000_000_000)
            }
            do {
                return try await YangAPI.data(make())
            } catch let error as YangAPI.APIError
                where error.status > 0 && error.status < 500 {
                throw error
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Wait for an iCloud/Files-provider item to materialise
    /// locally, with a visible note instead of a silent stall.
    private func ensureDownloaded(_ url: URL,
                                  stateID: UUID) async throws {
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isUbiquitousItem == true,
              values.ubiquitousItemDownloadingStatus != .current
        else { return }
        setUpload(stateID) { $0.note = "正在从 iCloud 下载…" }
        try FileManager.default
            .startDownloadingUbiquitousItem(at: url)
        for _ in 0..<300 {
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let status = (try? url.resourceValues(forKeys: keys))?
                .ubiquitousItemDownloadingStatus
            if status == .current { break }
        }
        setUpload(stateID) { $0.note = nil }
    }

    private func performUpload(stateID: UUID) async {
        guard let state = uploads.first(where: { $0.id == stateID }),
              let fileURL = state.fileURL else { return }
        let name = state.name
        // Scope was started at pick time and held in the
        // state; only start here if it was not (photo temp
        // files / retries after release).
        let scoped = state.scopedHeld
            || fileURL.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                fileURL.stopAccessingSecurityScopedResource()
                setUpload(stateID) { $0.scopedHeld = false }
            }
        }
        setUpload(stateID) {
            $0.status = .uploading
            $0.error = nil
        }
        do {
            // Files-provider / iCloud items may not be
            // downloaded yet; reading them cold fails or
            // stalls with no explanation.
            try await ensureDownloaded(fileURL, stateID: stateID)
            let size = (try FileManager.default.attributesOfItem(
                atPath: fileURL.path)[.size] as? NSNumber)?
                .int64Value ?? state.size
            setUpload(stateID) { $0.size = size }
            // 1 MB chunks: on a slow uplink a chunk finishes in
            // seconds, progress moves, and a retry re-sends little.
            let chunkSize = 1024 * 1024
            var uploadID = state.uploadID
            var received = Set<Int>()
            if let existing = uploadID {
                // Resume: ask the server which chunks it holds.
                if let object = try? await YangAPI.json(
                    "/tools/drive/api/upload/status?id=\(existing)"),
                   let list = object["received"] as? [Int] {
                    received = Set(list)
                } else {
                    uploadID = nil // session gone, start over
                }
            }
            if uploadID == nil {
                YangAPI.diag("drive_upload_init",
                             "name=\(name) size=\(size)")
                let initData = try await uploadRequest({
                    var request = YangAPI.request(
                        "/tools/drive/api/upload/init",
                        method: "POST",
                        body: ["name": name, "size": size,
                               "parent": state.parent,
                               "chunk_size": chunkSize])
                    request.timeoutInterval = 60
                    return request
                })
                let initObject = ((try? JSONSerialization
                    .jsonObject(with: initData))
                    as? [String: Any]) ?? [:]
                guard let newID = initObject["upload_id"] as? String
                else {
                    throw YangAPI.APIError(message: "上传初始化失败")
                }
                uploadID = newID
                setUpload(stateID) { $0.uploadID = newID }
            }
            guard let uploadID else {
                throw YangAPI.APIError(message: "上传初始化失败")
            }
            let totalChunks = max(
                1, Int((size + Int64(chunkSize) - 1)
                       / Int64(chunkSize)))
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }
            var sent: Int64 = received.reduce(0) { sum, index in
                sum + min(Int64(chunkSize),
                          max(0, size - Int64(index * chunkSize)))
            }
            setUpload(stateID) { $0.sent = sent }
            for index in 0..<totalChunks
            where !received.contains(index) {
                try handle.seek(
                    toOffset: UInt64(index * chunkSize))
                let chunk = handle.readData(ofLength: chunkSize)
                let started = Date()
                _ = try await uploadRequest {
                    var request = YangAPI.request(
                        "/tools/drive/api/upload/chunk"
                        + "?id=\(uploadID)&index=\(index)",
                        method: "POST")
                    request.setValue("application/octet-stream",
                                     forHTTPHeaderField: "Content-Type")
                    request.httpBody = chunk
                    // The shared session's 20 s request timeout
                    // kills chunks on slow uplinks; a chunk gets
                    // minutes, retries cover real drops.
                    request.timeoutInterval = 300
                    return request
                }
                sent += Int64(chunk.count)
                let elapsed = max(0.05,
                                  Date().timeIntervalSince(started))
                let instant = Double(chunk.count) / elapsed
                setUpload(stateID) {
                    $0.sent = sent
                    $0.speed = $0.speed == 0
                        ? instant
                        : $0.speed * 0.6 + instant * 0.4
                }
            }
            _ = try await uploadRequest {
                var request = YangAPI.request(
                    "/tools/drive/api/upload/complete",
                    method: "POST", body: ["id": uploadID])
                request.timeoutInterval = 300
                return request
            }
            setUpload(stateID) {
                $0.status = .done
                $0.sent = $0.size
                $0.speed = 0
            }
            if state.deleteAfter {
                try? FileManager.default.removeItem(at: fileURL)
            }
            Task {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                uploads.removeAll {
                    $0.id == stateID && $0.status == .done
                }
            }
        } catch {
            let message: String
            if let api = error as? YangAPI.APIError {
                message = api.message
            } else if let urlError = error as? URLError {
                message = urlError.code == .timedOut
                    ? "网络超时，已传部分保留，点重试续传"
                    : "网络中断，已传部分保留，点重试续传"
            } else if (error as NSError).domain
                        == NSCocoaErrorDomain {
                message = "读不到这个文件（可能还在 iCloud "
                    + "未下载，或已移动），重新选择再传"
            } else {
                message = "上传失败：" + YangAPI.friendly(error)
                    + "，已传部分保留，点重试续传"
            }
            setUpload(stateID) {
                $0.status = .failed
                $0.error = message
                $0.speed = 0
            }
            YangAPI.diag("drive_upload_failed",
                         "name=\(name) error=\(message)")
            let failedCount = uploads.filter {
                $0.status == .failed }.count
            let activeCount = uploads.filter {
                $0.status == .queued
                    || $0.status == .uploading }.count
            if activeCount == 0 {
                toast.show(failedCount > 1
                    ? "\(failedCount) 个文件上传失败，"
                      + "在队列里点重试"
                    : "\(name) 上传失败，可重试；"
                      + "仍不行到设置里上传诊断")
            }
        }
    }

    static func sizeText(_ bytes: Double) -> String {
        if bytes < 1024 { return "\(Int(bytes)) B" }
        if bytes < 1048576 {
            return String(format: "%.1f KB", bytes / 1024)
        }
        if bytes < 1073741824 {
            return String(format: "%.1f MB", bytes / 1048576)
        }
        return String(format: "%.2f GB", bytes / 1073741824)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"; return f
    }()

    static func dateText(_ at: Double) -> String {
        guard at > 0 else { return "" }
        return dateFormatter.string(
            from: Date(timeIntervalSince1970: at))
    }
}

/// Present the system share sheet from the top view controller
/// (used for downloaded files, where a SwiftUI sheet would race
/// the context menu dismissal).
func presentShare(_ items: [Any]) {
    DispatchQueue.main.async {
        presentShareOnMain(items)
    }
}

private func presentShareOnMain(_ items: [Any]) {
    guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive })
            as? UIWindowScene,
          var top = scene.keyWindow?.rootViewController
    else { return }
    while let presented = top.presentedViewController {
        top = presented
    }
    let controller = UIActivityViewController(
        activityItems: items, applicationActivities: nil)
    let mode = YangThemeMode(rawValue: UserDefaults.standard
        .string(forKey: YangThemeMode.storageKey) ?? "") ?? .auto
    controller.overrideUserInterfaceStyle = mode.interfaceStyle
    top.present(controller, animated: true)
}

// MARK: - Item model & thumbnail

struct DriveItem: Decodable, Identifiable, Equatable {
    var id: String
    var name: String
    var parent: String?
    var type: String?
    var size: Double?
    var mtime: Double?
    var encrypted: Bool?
    var deleted: Double?
    var directToken: String?
    /// Decrypt password carried into the preview (not from server).
    var password: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, parent, type, size, mtime, encrypted, deleted
        case directToken = "direct_token"
    }

    var isFolder: Bool { type == "folder" }
    var ext: String {
        (name.split(separator: ".").last.map(String.init) ?? "")
            .lowercased()
    }
    var isImage: Bool {
        ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif",
         "bmp", "tiff", "tif", "ico"]
            .contains(ext)
    }
    var isVideo: Bool {
        ["mp4", "mov", "m4v", "webm", "mkv", "avi", "mpeg",
         "mpg", "3gp", "ts"].contains(ext)
    }
    var isAudio: Bool {
        ["mp3", "m4a", "wav", "aac", "flac", "ogg", "aiff",
         "aif", "caf", "amr", "opus"].contains(ext)
    }
    var isText: Bool {
        ["txt", "md", "markdown", "json", "jsonl", "log", "csv",
         "tsv", "swift", "py", "js", "ts", "tsx", "jsx", "html",
         "htm", "css", "scss", "xml", "yml", "yaml", "toml",
         "ini", "conf", "env", "sh", "bash", "zsh", "go", "rs",
         "java", "kt", "kts", "c", "h", "cpp", "hpp", "cs",
         "php", "rb", "sql", "srt", "vtt", "ass", "lrc",
         "gitignore", "dockerfile"].contains(ext)
            || name.lowercased() == "dockerfile"
    }
    var isOffice: Bool {
        ["docx", "xlsx", "pptx", "doc", "xls", "ppt"].contains(ext)
    }
    var isArchive: Bool {
        ["zip", "tar", "gz", "tgz", "bz2", "xz", "rar", "7z",
         "zst"].contains(ext)
    }

    func withPassword(_ password: String) -> DriveItem {
        var copy = self
        copy.password = password
        return copy
    }
}

private struct DriveThumb: View {
    var item: DriveItem
    var large = false
    @State private var image: UIImage?
    /// Rows recycle on scroll; without a cache every pass
    /// re-downloaded the full image as its own thumbnail.
    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    YangTheme.aurora.opacity(0.5)
                    Image(systemName: symbol)
                        .font(.system(size: large ? 30 : 19,
                                      weight: .medium))
                        .foregroundStyle(YangTheme.accent)
                }
            }
        }
        .frame(width: large ? 76 : 46, height: large ? 76 : 46)
        .clipShape(RoundedRectangle(cornerRadius: large ? 18 : 13,
                                    style: .continuous))
        .task(id: item.id) { await loadThumb() }
    }

    private var symbol: String {
        if item.isFolder { return "folder.fill" }
        if item.isImage { return "photo" }
        if item.isVideo { return "film" }
        if item.isAudio { return "music.note" }
        if item.ext == "pdf" { return "doc.richtext" }
        if item.isArchive { return "archivebox" }
        if item.isText || item.isOffice { return "doc.text" }
        return "doc"
    }

    private func loadThumb() async {
        guard !item.isFolder, item.encrypted != true else { return }
        let cacheKey = "\(item.id)-\(item.mtime ?? 0)" as NSString
        if let cached = Self.cache.object(forKey: cacheKey) {
            image = cached
            return
        }
        let path: String?
        if item.isImage {
            path = "/tools/drive/api/download?id=\(item.id)&inline=1"
        } else if item.isVideo {
            path = "/tools/drive/api/thumb?id=\(item.id)"
        } else {
            path = nil
        }
        guard let path,
              let data = try? await YangAPI.data(
                YangAPI.request(path)),
              let loaded = UIImage(data: data) else { return }
        Self.cache.setObject(loaded, forKey: cacheKey)
        image = loaded
    }
}

/// Text-field alert content (SwiftUI alerts need the field inside).
private struct PromptFields: View {
    var prompt: DriveView.Prompt
    var onSubmit: (String) -> Void
    @State private var value = ""

    var body: some View {
        Group {
            if prompt.secure {
                SecureField(prompt.field, text: $value)
            } else {
                TextField(prompt.field, text: $value)
            }
            Button("取消", role: .cancel) {}
            Button("确定") { onSubmit(value) }
        }
        .onAppear {
            if case .rename(let item) = prompt {
                // Edit the stem only, like the web rename.
                if !item.isFolder, item.name.contains(".") {
                    value = String(item.name.dropLast(
                        item.ext.count + 1))
                } else {
                    value = item.name
                }
            }
        }
    }
}

// MARK: - Preview

private struct DrivePreview: View {
    var item: DriveItem
    var toast: ToastCenter
    var onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var text: String?
    @State private var editing = false
    @State private var entries: [String] = []
    @State private var pdfData: Data?
    @State private var status = "加载中…"
    @State private var player: AVPlayer?
    @State private var quickLookURL: URL?

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: UIScreen.main.bounds.width)
                    }
                } else if let player {
                    VideoPlayer(player: player)
                        .onAppear { player.play() }
                        .onDisappear { player.pause() }
                } else if let quickLookURL {
                    QuickLookView(url: quickLookURL)
                } else if let pdfData {
                    PDFKitView(data: pdfData)
                } else if text != nil {
                    textEditor
                } else if !entries.isEmpty {
                    List(Array(entries.enumerated()),
                         id: \.offset) { _, entry in
                        Text(entry)
                            .font(.subheadline)
                            .foregroundStyle(YangTheme.text)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                            .glassCard(radius: YangLayout.radiusRow)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(
                                top: 4, leading: 20,
                                bottom: 4, trailing: 20))
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                } else {
                    VStack(spacing: 12) {
                        Spacer()
                        if status == "加载中…" {
                            ProgressView()
                                .tint(YangTheme.secondary)
                        }
                        Text(status)
                            .foregroundStyle(YangTheme.secondary)
                            .multilineTextAlignment(.center)
                            .padding(20)
                            .glassCard(radius: YangLayout.radiusRow)
                            .padding(.horizontal, 24)
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(YangBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .tint(YangTheme.accent)
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("下载") { Task { await download() } }
                }
                if text != nil && item.isText && item.password == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button(editing ? "保存" : "编辑") {
                            if editing {
                                Task { await saveText() }
                            } else {
                                editing = true
                            }
                        }
                    }
                }
            }
        }
        .presentationDetents([.large])
        .task { await load() }
    }

    private var textEditor: some View {
        TextEditor(text: Binding(
            get: { text ?? "" },
            set: { text = $0 }))
            .font(.system(.body, design: .monospaced))
            .foregroundStyle(YangTheme.text)
            .scrollContentBackground(.hidden)
            .disabled(!editing)
            .padding(12)
            .glassCard(radius: YangLayout.radiusRow)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
    }

    private func load() async {
        do {
            if item.isImage {
                let data = try await fileData()
                guard let loaded = UIImage(data: data) else {
                    status = "图片无法显示，可下载查看"
                    return
                }
                image = loaded
            } else if item.isVideo || item.isAudio {
                if let password = item.password {
                    // Encrypted media: decrypt to a temp file first.
                    let data = try await decryptedData(password)
                    let file = FileManager.default.temporaryDirectory
                        .appendingPathComponent(item.name)
                    try data.write(to: file)
                    player = AVPlayer(url: file)
                } else {
                    let url = YangAPI.url(
                        "/tools/drive/api/stream?id=\(item.id)")
                    let asset = AVURLAsset(
                        url: url,
                        options: ["AVURLAssetHTTPHeaderFieldsKey":
                                    ["Authorization": "Bearer "
                                        + (YangAPI.deviceToken ?? "")]])
                    player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                }
            } else if item.ext == "pdf" {
                pdfData = try await fileData()
            } else if item.isText {
                if let password = item.password {
                    let data = try await decryptedData(password)
                    text = String(data: data, encoding: .utf8)
                        ?? "无法以文本显示"
                } else {
                    struct Payload: Decodable { var content: String? }
                    let payload = try await YangAPI.decode(
                        Payload.self,
                        "/tools/drive/api/text?id=\(item.id)")
                    text = payload.content ?? ""
                }
            } else if item.isOffice {
                struct Payload: Decodable { var html: String? }
                let payload = try await YangAPI.decode(
                    Payload.self, "/tools/drive/api/office?id=\(item.id)")
                text = Self.plainText(payload.html ?? "")
            } else if item.isArchive {
                struct Entry: Decodable {
                    var name: String?
                    var size: Double?
                }
                struct Payload: Decodable { var entries: [Entry]? }
                let payload = try await YangAPI.decode(
                    Payload.self,
                    "/tools/drive/api/archive?id=\(item.id)")
                entries = (payload.entries ?? []).map { entry in
                    (entry.name ?? "")
                        + (entry.size.map {
                            " · " + DriveView.sizeText($0) } ?? "")
                }
                if entries.isEmpty { status = "压缩包是空的" }
            } else {
                // QuickLook covers Office/iWork/RTF/EPUB and
                // most other document formats natively.
                let data = try await fileData()
                let file = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        item.name.replacingOccurrences(
                            of: "/", with: "_"))
                try data.write(to: file)
                if QLPreviewController.canPreview(file as NSURL) {
                    quickLookURL = file
                } else {
                    status = "这种文件不能预览，点左上角下载"
                }
            }
        } catch {
            status = "预览失败：" + YangAPI.friendly(error)
                + "，可下载查看"
            YangAPI.diag("drive_preview_failed",
                         item.name + " "
                         + YangAPI.friendly(error))
        }
    }

    private func fileData() async throws -> Data {
        if let password = item.password {
            return try await decryptedData(password)
        }
        return try await YangAPI.data(YangAPI.request(
            "/tools/drive/api/download?id=\(item.id)&inline=1"))
    }

    private func decryptedData(_ password: String) async throws -> Data {
        var request = YangAPI.request("/tools/drive/api/decrypt",
                                      method: "POST",
                                      body: ["id": item.id,
                                             "password": password,
                                             "inline": true])
        request.timeoutInterval = 60
        return try await YangAPI.data(request)
    }

    private func saveText() async {
        do {
            _ = try await YangAPI.json(
                "/tools/drive/api/text", method: "POST",
                body: ["id": item.id, "content": text ?? ""])
            editing = false
            toast.show("已保存")
            onChanged()
        } catch {
            toast.show("保存失败：" + YangAPI.friendly(error))
        }
    }

    private func download() async {
        do {
            let data = try await fileData()
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    item.name.replacingOccurrences(
                        of: "/", with: "_"))
            try data.write(to: file)
            presentShare([file])
        } catch {
            toast.show("下载失败：" + YangAPI.friendly(error))
        }
    }

    /// Office preview arrives as HTML; native shows its text
    /// (no web view anywhere in the app).
    private static func plainText(_ html: String) -> String {
        var text = html
        for tag in ["</p>", "</div>", "</tr>", "<br>", "<br/>",
                    "</h1>", "</h2>", "</h3>", "</li>"] {
            text = text.replacingOccurrences(of: tag, with: "\n")
        }
        text = text.replacingOccurrences(
            of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, value) in [("&nbsp;", " "), ("&amp;", "&"),
                                ("&lt;", "<"), ("&gt;", ">"),
                                ("&quot;", "\""), ("&#39;", "'")] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        let lines = text.split(separator: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        return lines.isEmpty ? "文档没有可显示的文字" : lines.joined(separator: "\n")
    }
}

/// Face-bound encryption key: random 32 bytes in the
/// Keychain, readable only after biometry. Used as the
/// server-side AES password so no password is ever typed.
enum FaceKeyStore {
    private static let service = "com.yang.workbench.drive-face-key"

    static func key() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecUseOperationPrompt as String: "验证面容使用加密",
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data {
            return data.base64EncodedString()
        }
        guard status == errSecItemNotFound else { return nil }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, 32, &bytes)
                == errSecSuccess else { return nil }
        let data = Data(bytes)
        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            [.biometryCurrentSet, .privateKeyUsage],
            &accessError) else { return nil }
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecValueData as String: data,
            kSecAttrAccessControl as String: access,
        ]
        guard SecItemAdd(add as CFDictionary, nil)
                == errSecSuccess else { return nil }
        return data.base64EncodedString()
    }
}

private struct QuickLookView: UIViewControllerRepresentable {
    var url: URL

    func makeUIViewController(context: Context)
        -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(
        _ controller: QLPreviewController, context: Context) {
        context.coordinator.url = url
        controller.reloadData()
    }

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(
            in controller: QLPreviewController) -> Int { 1 }
        func previewController(
            _ controller: QLPreviewController,
            previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

private struct PDFKitView: UIViewRepresentable {
    var data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(data: data)
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

// MARK: - Share sheets

private struct DriveShareSheet: View {
    var items: [DriveItem]
    var toast: ToastCenter

    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var title = ""
    @State private var hoursChoice = 0
    @State private var singleUse = false
    @State private var resultURL: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(items.map(\.name).joined(separator: "、"))
                        .font(.subheadline)
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
                Section("分享设置") {
                    TextField("标题（可空）", text: $title)
                    TextField("提取码（可空）", text: $code)
                    Toggle("单次有效（下载一次后关闭）",
                           isOn: $singleUse)
                    Picker("有效期", selection: $hoursChoice) {
                        Text("永久").tag(0)
                        Text("1 小时").tag(1)
                        Text("1 天").tag(24)
                        Text("7 天").tag(168)
                        Text("30 天").tag(720)
                    }
                }
                .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
                if let resultURL {
                    Section("链接") {
                        Text(resultURL)
                            .font(.footnote)
                            .textSelection(.enabled)
                        Button("复制链接") {
                            UIPasteboard.general.string = resultURL
                                + (code.isEmpty ? "" : "\n提取码：\(code)")
                            toast.show("分享链接已复制")
                        }
                        Button("分享…") {
                            presentShare([resultURL
                                + (code.isEmpty
                                   ? "" : "\n提取码：\(code)")])
                        }
                    }
                    .listRowBackground(Color.clear.glassCard(radius: YangLayout.radiusRow))
                    .listRowSeparator(.hidden)
                }
                Section {
                    Button {
                        Task { await create() }
                    } label: {
                        Text(busy ? "生成中…" : "生成分享链接")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .disabled(busy)
                    .yangGlassButton(prominent: true)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .scrollContentBackground(.hidden)
            .background(YangBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .foregroundStyle(YangTheme.text)
            .tint(YangTheme.accent)
            .navigationTitle("分享链接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func create() async {
        busy = true
        defer { busy = false }
        do {
            let object = try await YangAPI.json(
                "/tools/drive/api/share", method: "POST",
                body: ["ids": items.map(\.id),
                       "code": code.trimmingCharacters(in: .whitespaces),
                       "title": title.trimmingCharacters(in: .whitespaces),
                       "expires_hours": hoursChoice,
                       "single_use": singleUse])
            if let path = object["url"] as? String {
                resultURL = YangAPI.base.absoluteString + path
            } else {
                toast.show("生成失败，请稍后重试")
                YangAPI.diag("drive_share_create_failed",
                             "no url in response")
            }
        } catch {
            toast.show("生成失败：" + YangAPI.friendly(error))
            YangAPI.diag("drive_share_create_failed",
                         YangAPI.friendly(error))
        }
    }
}

/// 生成上传链接： expiry + optional password, then copy /
/// share the link. Guests upload into the current folder.
private struct UploadLinkSheet: View {
    var parent: String
    var toast: ToastCenter

    @Environment(\.dismiss) private var dismiss
    @State private var hoursChoice = 24
    @State private var usePassword = false
    @State private var password = ""
    @State private var resultURL: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("有效期") {
                    Picker("有效期", selection: $hoursChoice) {
                        Text("1 小时").tag(1)
                        Text("1 天").tag(24)
                        Text("7 天").tag(168)
                        Text("30 天").tag(720)
                        Text("永久").tag(0)
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.clear.glassCard(
                    radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
                Section("密码") {
                    Toggle("设置密码", isOn: $usePassword)
                    if usePassword {
                        SecureField("密码（至少 4 位）",
                                    text: $password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
                .listRowBackground(Color.clear.glassCard(
                    radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
                if let resultURL {
                    Section("链接") {
                        Text(resultURL)
                            .font(.footnote)
                            .textSelection(.enabled)
                        Button("复制链接") {
                            UIPasteboard.general.string = resultURL
                                + (usePassword
                                   ? "\n密码：\(password)" : "")
                            toast.show("上传链接已复制")
                        }
                        ShareLink(item: resultURL) {
                            Text("分享链接")
                        }
                    }
                    .listRowBackground(Color.clear.glassCard(
                        radius: YangLayout.radiusRow))
                    .listRowSeparator(.hidden)
                }
                Section {
                    Button(busy ? "生成中…" : "生成上传链接") {
                        Task { await create() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(busy || (usePassword
                                       && password.count < 4))
                }
                .listRowBackground(Color.clear.glassCard(
                    radius: YangLayout.radiusRow))
                .listRowSeparator(.hidden)
            }
            .scrollContentBackground(.hidden)
            .background(YangBackground())
            .navigationTitle("上传链接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func create() async {
        busy = true
        defer { busy = false }
        do {
            let object = try await YangAPI.json(
                "/tools/drive/api/upload-link", method: "POST",
                body: ["parent": parent,
                       "expires_hours": hoursChoice,
                       "password": usePassword ? password : ""])
            if let url = object["url"] as? String {
                resultURL = url
                YangAPI.haptic()
            } else {
                toast.show("生成失败，请稍后重试")
            }
        } catch {
            toast.show("生成失败：" + YangAPI.friendly(error))
            YangAPI.diag("drive_upload_link_failed",
                         YangAPI.friendly(error))
        }
    }
}

private struct DriveSharesList: View {
    var toast: ToastCenter

    @Environment(\.dismiss) private var dismiss
    @State private var shares: [ShareRecord] = []
    @State private var loaded = false
    @State private var loadFailed = false

    struct ShareRecord: Identifiable {
        var token: String
        var title: String
        var names: [String]
        var hasCode: Bool
        var expires: Double
        var closed: Bool
        var singleUse: Bool
        var views: Int
        var downloads: Int
        var lastClick: Double
        var id: String { token }
    }

    var body: some View {
        NavigationStack {
            List {
                if shares.isEmpty && loaded {
                    Text(loadFailed ? "读取失败" : "暂无分享记录")
                        .foregroundStyle(YangTheme.secondary)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(radius: YangLayout.radiusRow)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: 5, leading: 20, bottom: 5, trailing: 20))
                }
                ForEach(shares) { share in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(share.title.isEmpty
                             ? share.names.joined(separator: "、")
                             : share.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(YangTheme.text)
                        Text("/s/\(share.token)"
                             + (share.hasCode ? " · 有提取码" : "")
                             + (share.singleUse ? " · 单次" : "")
                             + (share.closed ? " · 已关闭"
                                : share.expires > 0
                                    ? " · \(DriveView.dateText(share.expires)) 过期"
                                    : " · 永久"))
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                        Text("点击 \(share.views) 次 · 下载 \(share.downloads) 次"
                             + (share.lastClick > 0
                                ? " · 最近 \(DriveView.dateText(share.lastClick))"
                                : " · 还没人打开"))
                            .font(.caption)
                            .foregroundStyle(YangTheme.accent)
                        if !share.closed {
                            HStack(spacing: 16) {
                                Button("复制链接") {
                                    UIPasteboard.general.string =
                                        "\(YangAPI.base.absoluteString)/s/\(share.token)"
                                    toast.show("分享链接已复制")
                                }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(YangTheme.accent)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .glassCapsule()
                                .buttonStyle(.plain)
                                Button("关闭分享") {
                                    Task { await close(share) }
                                }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .glassCapsule(
                                    tint: Color.red.opacity(0.14))
                                .buttonStyle(.plain)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(radius: YangLayout.radiusRow)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: 5, leading: 20, bottom: 5, trailing: 20))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(YangBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("分享记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
    }

    private func load() async {
        loadFailed = false
        if let object = try? await YangAPI.json(
            "/tools/drive/api/shares"),
           let items = object["shares"] as? [[String: Any]] {
            shares = items.compactMap { item in
                guard let token = item["token"] as? String
                else { return nil }
                return ShareRecord(
                    token: token,
                    title: item["title"] as? String ?? "",
                    names: item["names"] as? [String] ?? [],
                    hasCode: item["has_code"] as? Bool == true,
                    expires: (item["expires"] as? NSNumber)?
                        .doubleValue ?? 0,
                    closed: item["closed"] as? Bool == true,
                    singleUse: item["single_use"] as? Bool == true,
                    views: (item["views"] as? NSNumber)?
                        .intValue ?? 0,
                    downloads: (item["downloads"] as? NSNumber)?
                        .intValue ?? 0,
                    lastClick: (item["last_click_at"] as? NSNumber)?
                        .doubleValue ?? 0)
            }
        } else {
            loadFailed = true
        }
        loaded = true
    }

    private func close(_ share: ShareRecord) async {
        do {
            _ = try await YangAPI.json(
                "/tools/drive/api/share/close", method: "POST",
                body: ["token": share.token])
            toast.show("分享已关闭")
        } catch {
            toast.show("关闭失败：" + YangAPI.friendly(error))
        }
        await load()
    }
}

private struct FolderPicker: View {
    var title: String
    var onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var folders: [DriveItem] = []
    @State private var loadFailed = false

    var body: some View {
        NavigationStack {
            List {
                if loadFailed {
                    Text("文件夹读取失败，只能选择根目录")
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: 5, leading: 20, bottom: 5,
                            trailing: 20))
                }
                Button {
                    onPick("root")
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Label("全部文件（根目录）", systemImage: "folder")
                            .foregroundStyle(YangTheme.text)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YangTheme.secondary)
                    }
                    .padding(16)
                    .glassCard(radius: YangLayout.radiusRow, interactive: true)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(
                    top: 5, leading: 20, bottom: 5, trailing: 20))
                ForEach(folders) { folder in
                    Button {
                        onPick(folder.id)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Label(folder.name,
                                  systemImage: "folder.fill")
                                .foregroundStyle(YangTheme.text)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(YangTheme.secondary)
                        }
                        .padding(16)
                        .glassCard(radius: YangLayout.radiusRow, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: 5, leading: 20, bottom: 5, trailing: 20))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(YangBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            struct Payload: Decodable { var items: [DriveItem]? }
            if let payload = try? await YangAPI.decode(
                Payload.self, "/tools/drive/api/folders") {
                folders = (payload.items ?? [])
                    .sorted { $0.name < $1.name }
            } else {
                loadFailed = true
            }
        }
    }
}


/// Files picker presented directly via UIKit (asCopy: false,
/// security-scoped URLs in place). The SwiftUI sheet route
/// delayed seconds before showing; presenting from the top
/// view controller on tap is immediate.
enum DrivePickerPresenter {
    private static var coordinator: Coordinator?

    static func present(folderOnly: Bool = false,
                        onPick: @escaping ([URL]) -> Void) {
        // Caller presents from the add-sheet's onDismiss, so
        // no dismissal race and no artificial delay.
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes
                    .first(where: {
                        $0.activationState == .foregroundActive
                    }) as? UIWindowScene,
                  var top = scene.keyWindow?.rootViewController
            else {
                YangAPI.diag("drive_picker_present_failed",
                             "no foreground scene/root VC")
                onPick([])
                return
            }
            while let presented = top.presentedViewController {
                top = presented
            }
            if top is UIDocumentPickerViewController {
                YangAPI.diag("drive_picker_present_failed",
                             "picker already presented")
                return
            }
            let picker = UIDocumentPickerViewController(
                forOpeningContentTypes: folderOnly
                    ? [.folder]
                    : [.item, .data, .folder, .archive,
                       .audio, .movie, .image, .text, .pdf],
                asCopy: true)
            picker.allowsMultipleSelection = true
            let coordinator = Coordinator { urls in
                self.coordinator = nil
                onPick(urls)
            }
            self.coordinator = coordinator
            picker.delegate = coordinator
            YangAPI.diag("drive_picker_presented",
                         "top=\(type(of: top))")
            top.present(picker, animated: true)
        }
    }

    final class Coordinator: NSObject,
        UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }
        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
        func documentPickerWasCancelled(
            _ controller: UIDocumentPickerViewController) {
            YangAPI.diag("drive_picker_cancelled")
            onPick([])
        }
    }
}

/// Shared upload queue state (see DriveView.uploadCenter).
@MainActor
final class DriveUploadCenter: ObservableObject {
    static let shared = DriveUploadCenter()
    @Published var uploads: [DriveView.UploadState] = []
    var running = false
    var backgroundTask: UIBackgroundTaskIdentifier = .invalid
}
