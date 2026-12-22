import SwiftUI
import UIKit

/// 荣耀工作台: one fused scrolling page (2026-12-18) — no
/// 知识库/门店/分析 tabs. Top: 经营概览 (今日销售 swipe cards,
/// 销售排名, 本月明细, 库存, 成本) from the live store backend
/// (GET /api/store/summary, /api/store/sales?scope=month,
/// /api/store/costs), local store data as offline fallback.
/// Below: the 知识库 book (chapters + full-text search +
/// in-app add/edit/delete). Top-right: the fixed 专属上传链接
/// (GET /api/store/upload-link) + 日报表产出
/// (GET /api/store/daily.xlsx download + share).
/// iOS owner token only, like drive/remote.
struct HonorView: View {
    /// Full app passes onBack; the honor single is a root
    /// page: no back, gear (beside the upload-link button)
    /// opens its own settings. The 目录 chevron inside the
    /// knowledge book is internal and stays.
    var onBack: (() -> Void)? = nil
    var onOpenSettings: () -> Void = {}

    @StateObject private var toast = ToastCenter()
    @State private var unlocked: Bool?
    /// Live store backend (5.1): summary + 本月销售明细 +
    /// 成本表. Nil/empty until they answer — the overview
    /// then computes locally from `store`, so the page is
    /// never blank or blocked on the network.
    @State private var summary: HonorStoreSummary?
    @State private var monthSales: [HonorSaleItem] = []
    @State private var monthSalesTotal = 0
    @State private var costsData: HonorCostsData?
    @State private var fixedUploadURL: String?
    @State private var loadingStore = false
    @State private var salesPage = 0
    @State private var rankingScope = 0  // 0 今日 / 1 本月
    @State private var showAllMonthDetail = false
    @State private var showAllMonthItems = false
    @State private var showAllCosts = false
    // Offline-first: the whole catalog + store live in a local
    // database file on the phone (downloaded once, then kept
    // current by version check). Browsing, category filtering
    // and full-text search all run locally — zero network wait,
    // works offline. The server stays the source of truth.
    @State private var db: HonorLocalDB? = HonorLocalDB.cached()
    @State private var entries: [HonorSummary] = []
    @State private var totalEntries: Int = 0
    @State private var visibleCount = 50
    @State private var syncing = false
    @State private var syncFailed = false
    @State private var searchTask: Task<Void, Never>?
    // Same cached load as `db` above (5.2: this used to
    // read + decode the whole database a second time,
    // synchronously, on every entry to the page).
    @State private var store = HonorLocalDB.cached()?.store
        ?? HonorStoreData()

    private var categories: [HonorCategoryMeta] {
        (db?.categories ?? []).map {
            HonorCategoryMeta(id: $0.id, name: $0.name,
                              items: $0.items.count)
        }
    }
    private var catalogNote: String { db?.note ?? "" }
    private var catalogUpdated: String { db?.updatedAt ?? "" }
    @State private var loading = false
    @State private var loadFailed = false
    @State private var saving = false
    @State private var search = ""
    @State private var categoryID = "home"
    @State private var prefs = HonorPrefs.load()
    @State private var selectedFilter: String?
    @State private var detailEntry: HonorSummary?
    @State private var collapsedGroups: Set<String> = []
    @State private var entryForm: EditingEntry?
    @State private var savingCatalog = false
    @State private var form: FormKind?
    @State private var showUpload = false
    @State private var updateAlert: String?
    @FocusState private var searchFocused: Bool
    @State private var pendingDelete: PendingDelete?
    @State private var syncQueued = false
    /// Book reading: sections expanded to full text inline.
    @State private var expandedEntries: Set<String> = []

    private enum FormKind: Identifiable {
        case inventory, operation, cost
        var id: Self { self }
    }

    private struct EditingEntry: Identifiable {
        var categoryID: String
        var item: HonorItem?
        var id: String { item?.id ?? "new" }
    }

    private enum PendingDelete: Identifiable {
        case inventory(Int), operation(Int), cost(Int)
        case catalog(String)
        var id: String {
            switch self {
            case .inventory(let i): return "inventory-\(i)"
            case .operation(let i): return "operation-\(i)"
            case .cost(let i): return "cost-\(i)"
            case .catalog(let id): return "catalog-" + id
            }
        }
        var label: String {
            switch self {
            case .inventory: return "这条库存"
            case .operation: return "这条经营记录"
            case .cost: return "这条成本记录"
            case .catalog: return "这条知识条目"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            NativePageHeader(title: "荣耀工作台", onBack: onBack) {
                HStack(spacing: 8) {
                    if unlocked == true {
                        headerButton("link", "专属上传链接") {
                            showUpload = true
                        }
                    }
                    settingsButton
                }
            }
            Group {
                if unlocked == nil {
                    Spacer()
                    ProgressView().tint(YangTheme.secondary)
                    Spacer()
                } else if unlocked == false {
                    AuthGateView(title: "荣耀工作台") {
                        unlocked = true
                        Task {
                            await load()
                            await loadStore()
                        }
                    }
                } else {
                    content
                }
            }
        }
        .toastOverlay(toast)
        .task {
            applyLocal()
            guard unlocked == nil else { return }
            let ok = await YangAPI.ensureSession()
            unlocked = ok
            if ok {
                await load()
                await loadStore()
            }
        }
        .sheet(isPresented: $showUpload) {
            HonorUploadSheet(
                lastUpload: db?.lastUploadSummary,
                initialURL: fixedUploadURL,
                onReportProduced: {
                    Task {
                        await load(announce: false)
                        await loadStore()
                    }
                })
                .yangThemeScheme()
        }
        .alert("资料库有更新", isPresented: Binding(
            get: { updateAlert != nil },
            set: { if !$0 { updateAlert = nil } })) {
            Button("知道了", role: .cancel) { updateAlert = nil }
        } message: {
            Text(updateAlert ?? "")
        }
        .sheet(item: $detailEntry) { entry in
            HonorEntryDetail(
                entry: entry,
                text: db?.item(id: entry.id)?.body ?? entry.excerpt,
                isFavorite: prefs.favorites.contains(entry.id),
                onFavorite: { toggleFavorite(entry.id) },
                onEdit: {
                    detailEntry = nil
                    Task { await editEntry(entry) }
                },
                onDelete: {
                    detailEntry = nil
                    pendingDelete = .catalog(entry.id)
                })
                .yangThemeScheme()
        }
        .sheet(item: $form) { kind in
            formSheet(kind)
                .yangThemeScheme()
        }
        .sheet(item: $entryForm) { editing in
            HonorEntryForm(
                categories: categories,
                initialCategoryID: editing.categoryID,
                item: editing.item,
                onSave: { targetCategoryID, item in
                    entryForm = nil
                    saveEntry(item,
                              toCategory: targetCategoryID)
                },
                onCancel: { entryForm = nil })
                .yangThemeScheme()
        }
        .alert(
            "删除\(pendingDelete?.label ?? "")？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } })) {
            Button("删除", role: .destructive) {
                if let pendingDelete { delete(pendingDelete) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        }
    }

    /// Fused page: 经营概览 on top, 知识库 book below, one
    /// scroll. Drilling into a chapter or searching collapses
    /// the overview so reading/search results start at the
    /// top; returning to 目录 (or clearing search) brings it
    /// back. No tabs anywhere.
    private var showOverview: Bool {
        categoryID == "home" && !isSearching
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading,
                   spacing: YangLayout.sectionGap) {
                if showOverview {
                    overviewSection
                    Divider()
                        .overlay(YangTheme.divider)
                }
                if loading && categories.isEmpty {
                    skeleton
                } else if loadFailed && categories.isEmpty {
                    emptyText("读取失败，下拉重试")
                } else {
                    catalogSection
                }
            }
            .yangPageColumn()
            .padding(.top, 8)
            .animation(YangMotion.quick, value: showOverview)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            await load()
            await loadStore()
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

    private func headerButton(
        _ icon: String, _ label: String,
        action: @escaping () -> Void) -> some View {
        Button {
            YangAPI.haptic()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(YangTheme.text)
                .frame(width: 38, height: 38)
                .glassCapsule()
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(YangTheme.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
    }

    // MARK: - 知识库

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ProgressView().tint(YangTheme.secondary)
                Text("正在加载知识库…")
                    .font(.subheadline)
                    .foregroundStyle(YangTheme.secondary)
            }
            ForEach(0..<5, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(YangTheme.secondary.opacity(0.18))
                        .frame(width: 160, height: 16)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(YangTheme.secondary.opacity(0.12))
                        .frame(height: 12)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(YangTheme.secondary.opacity(0.12))
                        .frame(width: 220, height: 12)
                }
                .padding(YangLayout.cardHorizontal)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(radius: YangLayout.radiusCard)
            }
        }
        .padding(.top, 12)
    }

    private var isSearching: Bool {
        !search.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private var catalogSection: some View {
        HStack(spacing: 8) {
            searchField
            Button {
                entryForm = EditingEntry(
                    categoryID: categories.contains(
                        where: { $0.id == categoryID })
                        ? categoryID
                        : (categories.first?.id ?? ""),
                    item: nil)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(YangTheme.text)
                    .frame(width: 42, height: 42)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("新增条目")
            .disabled(categories.isEmpty || savingCatalog)
        }
        syncStatusLine
        if loading && categories.isEmpty {
            HStack(spacing: 8) {
                Spacer()
                ProgressView().tint(YangTheme.secondary)
                Text("正在下载资料库到本地…")
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                Spacer()
            }
            .padding(.vertical, 24)
        } else if isSearching {
            entryList(title: "搜索结果 · \(totalEntries) 条（清空搜索回目录）")
        } else if categoryID == "home" {
            catalogHome
        } else {
            categoryPage
        }
    }

    // MARK: 目录首页: 收藏/最近/常用置顶 + 大类分组

    private var favoriteEntries: [HonorSummary] {
        prefs.favorites.compactMap { summary(id: $0) }
    }
    private var recentEntries: [HonorSummary] {
        prefs.recents.compactMap { summary(id: $0) }
    }
    private func summary(id: String) -> HonorSummary? {
        db?.summary(id: id)
    }

    @ViewBuilder
    private var catalogHome: some View {
        bookHeader
        if !favoriteEntries.isEmpty {
            pinnedSection("收藏", icon: "star.fill",
                          entries: favoriteEntries,
                          pageID: "fav")
        }
        if !recentEntries.isEmpty {
            pinnedSection("最近看过", icon: "clock",
                          entries: recentEntries,
                          pageID: "recent")
        }
        let frequent = categories
            .filter { (prefs.categoryOpens[$0.id] ?? 0) > 0 }
            .sorted {
                (prefs.categoryOpens[$0.id] ?? 0)
                    > (prefs.categoryOpens[$1.id] ?? 0)
            }
            .prefix(6)
        if !frequent.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                YangSectionTitle("常用分类")
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(Array(frequent)) { category in
                            Button {
                                openCategory(category.id)
                            } label: {
                                Text(category.name)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(YangTheme.text)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .glassCapsule(
                                        tint: YangTheme.accent
                                            .opacity(0.16))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }
        }
        ForEach(Array(catalogGroups.enumerated()),
                id: \.element.name) { index, group in
            groupSection(group, chapter: index + 1)
        }
        Text([catalogNote,
              catalogUpdated.isEmpty
                  ? "" : "资料更新 \(catalogUpdated)"]
            .filter { !$0.isEmpty }
            .joined(separator: "\n"))
            .font(.footnote)
            .foregroundStyle(YangTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Book cover + table of contents header (2026-12-18):
    /// the catalog reads like a book -- chapters, sections,
    /// continue-reading -- not a list of separate cards.
    private var bookHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "book.closed.fill")
                    .font(.title3)
                    .foregroundStyle(YangTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("荣耀知识库")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(YangTheme.text)
                    Text("\(categories.count) 类 · \(categories.reduce(0) { $0 + $1.items }) 条 · 目录")
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                }
                Spacer()
            }
            if let last = recentEntries.first {
                Button {
                    detailEntry = last
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bookmark.fill")
                            .font(.caption)
                        Text("继续阅读：\(last.title)")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(YangTheme.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(YangLayout.cardHorizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private func pinnedSection(_ title: String, icon: String,
                               entries: [HonorSummary],
                               pageID: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                YangSectionTitle(title)
                Spacer()
                if entries.count > 5 {
                    Button("全部 \(entries.count)") {
                        categoryID = pageID
                        selectedFilter = nil
                        visibleCount = 50
                        applyLocal()
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(YangTheme.accent)
                    .buttonStyle(.plain)
                }
            }
            entryRows(Array(entries.prefix(5)),
                      showCategory: true)
        }
    }

    private struct CatalogGroup {
        var name: String
        var icon: String
        var categories: [HonorCategoryMeta]
        var total: Int { categories.reduce(0) { $0 + $1.items } }
    }

    /// 31 个分类归到 6 个大类, 目录一眼扫完; 新分类按
    /// 关键词自动落组, 落不了进「其他」.
    private var catalogGroups: [CatalogGroup] {
        let defs: [(String, String, [String])] = [
            ("产品", "iphone",
             ["机型", "平板", "笔记本", "穿戴", "配件",
              "技术", "MagicOS", "构建"]),
            ("销售", "bubble.left.and.bubble.right",
             ["话术", "异议", "成交", "竞品"]),
            ("门店经营", "storefront",
             ["经营", "运营SOP", "陈列", "库存", "数据分析",
              "渠道", "团购", "线上"]),
            ("团队", "person.2",
             ["员工", "培训", "KPI", "薪酬", "考核"]),
            ("用户与服务", "heart",
             ["售后", "保修", "以旧换新", "分期", "客户",
              "私域", "社群", "直播", "客诉"]),
            ("品牌", "flag", ["发展史", "新闻", "动向"]),
        ]
        var used: Set<String> = []
        var groups: [CatalogGroup] = []
        for (name, icon, keys) in defs {
            let cats = categories.filter { category in
                !used.contains(category.id) && keys.contains {
                    category.name.contains($0)
                }
            }
            cats.forEach { used.insert($0.id) }
            if !cats.isEmpty {
                groups.append(CatalogGroup(
                    name: name, icon: icon, categories: cats))
            }
        }
        let rest = categories.filter { !used.contains($0.id) }
        if !rest.isEmpty {
            groups.append(CatalogGroup(
                name: "其他", icon: "square.grid.2x2",
                categories: rest))
        }
        return groups
    }

    private func groupSection(_ group: CatalogGroup,
                              chapter: Int) -> some View {
        let collapsed = collapsedGroups.contains(group.name)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(YangMotion.quick) {
                    if collapsed {
                        collapsedGroups.remove(group.name)
                    } else {
                        collapsedGroups.insert(group.name)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: group.icon)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(YangTheme.accent)
                        .frame(width: 22)
                    Text("第\(chapter)章 · \(group.name)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(YangTheme.text)
                    Text("\(group.categories.count) 类 · \(group.total) 条")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                    Spacer()
                    Image(systemName: collapsed
                          ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !collapsed {
                VStack(spacing: 0) {
                    ForEach(Array(group.categories.enumerated()),
                            id: \.element.id) { index, category in
                        Button {
                            openCategory(category.id)
                        } label: {
                            HStack(spacing: 10) {
                                Text(category.name)
                                    .font(.subheadline)
                                    .foregroundStyle(YangTheme.text)
                                Text(String(repeating: "·",
                                            count: 40))
                                    .font(.caption)
                                    .foregroundStyle(
                                        YangTheme.secondary
                                            .opacity(0.5))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .clipped()
                                Text("\(category.items)")
                                    .font(.footnote)
                                    .foregroundStyle(
                                        YangTheme.secondary)
                                    .monospacedDigit()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(
                                        .semibold))
                                    .foregroundStyle(
                                        YangTheme.secondary)
                            }
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < group.categories.count - 1 {
                            YangRowDivider()
                        }
                    }
                }
                .yangGroupedCard()
            }
        }
    }

    private func openCategory(_ id: String) {
        categoryID = id
        selectedFilter = nil
        visibleCount = 50
        prefs.categoryOpens[id, default: 0] += 1
        prefs.save()
        YangAPI.haptic()
        applyLocal()
    }

    // MARK: 分类页: 系列分组 + 标签筛选 + 紧凑列表

    private var pageTitle: String {
        switch categoryID {
        case "fav": return "收藏"
        case "recent": return "最近看过"
        default:
            return categories.first { $0.id == categoryID }?
                .name ?? "知识库"
        }
    }

    @ViewBuilder
    private var categoryPage: some View {
        HStack(spacing: 8) {
            Button {
                categoryID = "home"
                selectedFilter = nil
                applyLocal()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.semibold))
                    Text("目录")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(YangTheme.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(pageTitle)
                .font(.headline)
                .foregroundStyle(YangTheme.text)
            Text("\(totalEntries) 条")
                .font(.footnote)
                .foregroundStyle(YangTheme.secondary)
            Spacer()
        }
        filterChips
        entryList(title: nil)
    }

    /// 分类内快速定位: 系列/标签高频项一排胶囊.
    @ViewBuilder
    private var filterChips: some View {
        let filters = categoryFilters
        if filters.count > 1 {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    filterChip(nil, "全部")
                    ForEach(filters, id: \.self) { filter in
                        filterChip(filter, filter)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var categoryFilters: [String] {
        guard let db,
              let category = db.categories.first(
                where: { $0.id == categoryID })
        else { return [] }
        var counts: [String: Int] = [:]
        for item in category.items {
            if !item.series.isEmpty {
                counts[item.series, default: 0] += 1
            }
            for tag in item.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .filter { $0.value >= 2 }
            .sorted { $0.value > $1.value }
            .prefix(14)
            .map(\.key)
    }

    private func filterChip(_ value: String?,
                            _ name: String) -> some View {
        let active = selectedFilter == value
        return Button {
            selectedFilter = value
            visibleCount = 50
            YangAPI.haptic()
            applyLocal()
        } label: {
            Text(name)
                .font(.footnote.weight(
                    active ? .semibold : .medium))
                .foregroundStyle(YangTheme.text)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .glassCapsule(
                    tint: active
                        ? YangTheme.accent.opacity(0.20) : nil)
        }
        .buttonStyle(.plain)
    }

    // MARK: 紧凑条目列表

    @ViewBuilder
    private func entryList(title: String?) -> some View {
        if let title {
            Text(title)
                .font(.footnote)
                .foregroundStyle(YangTheme.secondary)
        }
        if entries.isEmpty {
            emptyText(isSearching ? "没有搜到相关条目"
                                  : "这里还没有条目")
        } else if isSearching {
            searchPreview
        } else if categoryID == "fav"
                    || categoryID == "recent" {
            entryRows(entries, showCategory: true)
        } else {
            readingView
        }
        if entries.count < totalEntries {
            Button("加载更多（\(entries.count)/\(totalEntries)）") {
                loadMore()
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(YangTheme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .buttonStyle(.plain)
        }
    }

    /// Category = one chapter read continuously: sections
    /// flow in a single page (title + body), expand inline,
    /// no per-entry cards (2026-12-18).
    private var readingView: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()),
                    id: \.element.id) { index, entry in
                readingSection(entry)
                    .onAppear {
                        if entry.id == entries.last?.id {
                            loadMore()
                        }
                    }
                if index < entries.count - 1 {
                    YangRowDivider()
                        .padding(.vertical, 14)
                }
            }
        }
        .padding(YangLayout.cardHorizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private func readingSection(_ entry: HonorSummary)
        -> some View {
        let body = db?.item(id: entry.id)?.body ?? entry.excerpt
        let expanded = expandedEntries.contains(entry.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(entry.title)
                    .font(.headline)
                    .foregroundStyle(YangTheme.text)
                if prefs.favorites.contains(entry.id) {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(YangTheme.accent)
                }
                Spacer(minLength: 4)
                Button {
                    toggleFavorite(entry.id)
                } label: {
                    Image(systemName: prefs.favorites
                        .contains(entry.id)
                        ? "star.fill" : "star")
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收藏")
            }
            let meta = metaText(entry, showCategory: false)
            if !meta.isEmpty {
                Text(meta)
                    .font(.caption)
                    .foregroundStyle(YangTheme.accent)
            }
            Text(body)
                .font(.subheadline)
                .foregroundStyle(YangTheme.text.opacity(0.88))
                .lineSpacing(4)
                .lineLimit(expanded ? nil : 6)
                .textSelection(.enabled)
            HStack(spacing: 16) {
                if body.count > 220 {
                    Button(expanded ? "收起" : "展开全文") {
                        if expanded {
                            expandedEntries.remove(entry.id)
                        } else {
                            expandedEntries.insert(entry.id)
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(YangTheme.accent)
                    .buttonStyle(.plain)
                }
                Button("详情") {
                    prefs.recents.removeAll { $0 == entry.id }
                    prefs.recents.insert(entry.id, at: 0)
                    prefs.recents = Array(
                        prefs.recents.prefix(50))
                    prefs.save()
                    detailEntry = entry
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(YangTheme.secondary)
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Search preview grouped by category: one block per
    /// category, title + two-line excerpt, tap for detail.
    private var searchPreview: some View {
        let groups = Dictionary(grouping: entries,
                                by: \.categoryName)
        return LazyVStack(alignment: .leading,
                      spacing: YangLayout.sectionGap) {
            ForEach(groups.keys.sorted(), id: \.self) { name in
                VStack(alignment: .leading, spacing: 8) {
                    YangSectionTitle(
                        "\(name) · \(groups[name]?.count ?? 0) 条")
                    entryRows(groups[name] ?? [],
                              showCategory: false)
                }
            }
        }
    }


    private func entryRows(_ list: [HonorSummary],
                           showCategory: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(list.enumerated()),
                    id: \.element.id) { index, entry in
                entryRow(entry, showCategory: showCategory)
                    .onAppear {
                        if entry.id == entries.last?.id {
                            loadMore()
                        }
                    }
                if index < list.count - 1 {
                    YangRowDivider()
                }
            }
        }
        .yangGroupedCard()
    }

    private func entryRow(_ entry: HonorSummary,
                          showCategory: Bool) -> some View {
        Button {
            prefs.recents.removeAll { $0 == entry.id }
            prefs.recents.insert(entry.id, at: 0)
            prefs.recents = Array(prefs.recents.prefix(50))
            prefs.save()
            detailEntry = entry
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YangTheme.text)
                            .lineLimit(1)
                        if prefs.favorites.contains(entry.id) {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundStyle(YangTheme.accent)
                        }
                    }
                    let meta = metaText(entry,
                                        showCategory: showCategory)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(YangTheme.accent)
                            .lineLimit(1)
                    }
                    if !entry.excerpt.isEmpty {
                        Text(entry.excerpt)
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func metaText(_ entry: HonorSummary,
                          showCategory: Bool) -> String {
        ([showCategory ? entry.categoryName : "",
          entry.series] + entry.tags.prefix(3))
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func toggleFavorite(_ id: String) {
        if prefs.favorites.contains(id) {
            prefs.favorites.removeAll { $0 == id }
        } else {
            prefs.favorites.insert(id, at: 0)
        }
        prefs.save()
        YangAPI.haptic()
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(YangTheme.secondary)
            TextField("搜标题、正文、标签", text: $search)
                .font(.subheadline)
                .foregroundStyle(YangTheme.text)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .onChange(of: search) { _ in scheduleSearch() }
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(YangTheme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .glassCapsule(interactive: false)
    }

    // MARK: - 经营概览 (fused top of the page)

    /// One day of sales for the swipe cards / 本月明细.
    private struct DaySales: Identifiable {
        var date: String
        var amount: Double
        var qty: Int
        var orders: Int = 0
        var profit: Double = 0
        var note: String = ""
        var id: String { date }
    }

    private var todayKey: String { honorToday() }
    private var yesterdayKey: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(
            from: Calendar.current.date(
                byAdding: .day, value: -1, to: Date()) ?? Date())
    }
    private var monthPrefix: String { String(todayKey.prefix(7)) }

    private func localDay(_ key: String) -> DaySales {
        let rows = store.operations.filter {
            String($0.date.prefix(10)) == key
        }
        return DaySales(
            date: key,
            amount: rows.reduce(0) { $0 + $1.salesAmount },
            qty: rows.reduce(0) { $0 + $1.salesQty },
            note: rows.map(\.note)
                .filter { !$0.isEmpty }
                .joined(separator: " · "))
    }

    /// 本月明细 grouped by day from GET /api/store/sales
    /// items (newest first). Empty when the backend has not
    /// answered — callers fall back to local operations.
    private var serverMonthDays: [DaySales] {
        var byDate: [String: DaySales] = [:]
        var ordersByDate: [String: Set<String>] = [:]
        for item in monthSales {
            let key = String(item.date.prefix(10))
            guard key.count == 10 else { continue }
            var day = byDate[key]
                ?? DaySales(date: key, amount: 0, qty: 0)
            day.amount += item.amount
            day.qty += item.qty
            day.profit += item.profit
            if !item.order.isEmpty {
                ordersByDate[key, default: []].insert(item.order)
            }
            byDate[key] = day
        }
        for key in byDate.keys {
            byDate[key]?.orders = ordersByDate[key]?.count ?? 0
        }
        return byDate.values.sorted { $0.date > $1.date }
    }

    /// Swipe cards: today first, then recent days. Server
    /// 本月明细 grouped by day wins; today's card always
    /// shows the summary `today` aggregate exactly (the
    /// 明细 list is capped at 500 rows). Today/yesterday
    /// are always present (zero-filled) so the card never
    /// jumps.
    private var dailyCards: [DaySales] {
        var byDate: [String: DaySales] = [:]
        if summary != nil {
            for day in serverMonthDays { byDate[day.date] = day }
        } else {
            for row in store.operations {
                let key = String(row.date.prefix(10))
                guard key.count == 10 else { continue }
                var day = byDate[key]
                    ?? DaySales(date: key, amount: 0, qty: 0)
                day.amount += row.salesAmount
                day.qty += row.salesQty
                if !row.note.isEmpty {
                    day.note = [day.note, row.note]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                }
                byDate[key] = day
            }
        }
        if byDate[todayKey] == nil {
            byDate[todayKey] = summary == nil
                ? localDay(todayKey)
                : DaySales(date: todayKey, amount: 0, qty: 0)
        }
        if byDate[yesterdayKey] == nil {
            byDate[yesterdayKey] = summary == nil
                ? localDay(yesterdayKey)
                : DaySales(date: yesterdayKey, amount: 0, qty: 0)
        }
        if let today = summary?.today {
            byDate[todayKey] = DaySales(
                date: todayKey, amount: today.amount,
                qty: today.qty, orders: today.orders,
                profit: today.profit)
        }
        return byDate.values
            .sorted { $0.date > $1.date }
            .prefix(7)
            .map { $0 }
    }

    private var monthLocal: DaySales {
        let rows = store.operations.filter {
            $0.date.hasPrefix(monthPrefix)
        }
        return DaySales(
            date: monthPrefix,
            amount: rows.reduce(0) { $0 + $1.salesAmount },
            qty: rows.reduce(0) { $0 + $1.salesQty })
    }
    private var monthAmount: Double {
        summary?.monthAgg.amount ?? monthLocal.amount
    }
    private var monthQty: Int {
        summary?.monthAgg.qty ?? monthLocal.qty
    }
    private var monthCostsLocal: Double {
        store.costs.filter { $0.date.hasPrefix(monthPrefix) }
            .reduce(0) { $0 + $1.amount }
    }
    /// 本月考核成本 (summary month_agg.cost).
    private var monthCosts: Double {
        summary?.monthAgg.cost ?? monthCostsLocal
    }
    private var monthGross: Double {
        summary?.monthAgg.profit ?? (monthAmount - monthCosts)
    }

    private var monthDetailDays: [DaySales] {
        if summary != nil { return serverMonthDays }
        var byDate: [String: DaySales] = [:]
        for row in store.operations
        where row.date.hasPrefix(monthPrefix) {
            let key = String(row.date.prefix(10))
            var day = byDate[key]
                ?? DaySales(date: key, amount: 0, qty: 0)
            day.amount += row.salesAmount
            day.qty += row.salesQty
            if !row.note.isEmpty {
                day.note = [day.note, row.note]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
            }
            byDate[key] = day
        }
        return byDate.values.sorted { $0.date > $1.date }
    }

    private var storeIsEmpty: Bool {
        guard store.inventory.isEmpty
            && store.operations.isEmpty
            && store.costs.isEmpty else { return false }
        guard let summary else { return true }
        return summary.salesCount == 0
            && summary.inventory.count == 0
            && summary.costsCount == 0
    }

    @ViewBuilder
    private var overviewSection: some View {
        VStack(alignment: .leading,
               spacing: YangLayout.sectionGap) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("经营概览")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(YangTheme.text)
                Text(summary == nil
                     ? "本地计算"
                     : "服务器数据 · \(summary?.date ?? todayKey)")
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                Spacer()
                if loadingStore {
                    ProgressView()
                        .tint(YangTheme.secondary)
                        .controlSize(.small)
                }
            }
            if storeIsEmpty {
                VStack(spacing: 6) {
                    Text("还没有门店数据")
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                    Text("点右上角链接按钮，用固定专属链接上传日报表；"
                         + "也可以在下面各小节手动录入")
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .padding(.horizontal, YangLayout.cardHorizontal)
                .glassCard(radius: YangLayout.radiusCard)
            }
            salesPager
            rankingSection
            monthDetailSection
            inventorySection
            costSection
            if let summary {
                Text(summary.sourcesText)
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
            }
        }
    }

    // MARK: 今日销售左右滑卡

    private func dayLabel(_ key: String) -> String {
        if key == todayKey { return "今日销售" }
        if key == yesterdayKey { return "昨日销售" }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: key) else {
            return key
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd EEE"
        return formatter.string(from: date) + " 销售"
    }

    private var vsYesterdayText: String? {
        let today = dailyCards.first { $0.date == todayKey }
        let yesterday = dailyCards.first {
            $0.date == yesterdayKey
        }
        guard let today, let yesterday, yesterday.amount > 0
        else { return nil }
        let pct = (today.amount - yesterday.amount)
            / yesterday.amount * 100
        return "较昨日 \(pct >= 0 ? "+" : "")"
            + String(format: "%.1f%%", pct)
    }

    private var salesPager: some View {
        let cards = dailyCards
        return VStack(spacing: 8) {
            TabView(selection: $salesPage) {
                ForEach(Array(cards.enumerated()),
                        id: \.element.id) { index, day in
                    salesCard(day)
                        .padding(.horizontal, 2)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 156)
            if cards.count > 1 {
                HStack(spacing: 6) {
                    ForEach(cards.indices, id: \.self) { index in
                        Capsule()
                            .fill(index == salesPage
                                  ? YangTheme.accent
                                  : YangTheme.secondary
                                      .opacity(0.35))
                            .frame(width: index == salesPage
                                   ? 18 : 7, height: 7)
                    }
                }
                .animation(YangMotion.spring, value: salesPage)
            }
        }
        .onChange(of: cards.count) { count in
            if salesPage >= count { salesPage = 0 }
        }
    }

    private func salesCard(_ day: DaySales) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(dayLabel(day.date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.secondary)
                Text(day.date)
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
                    .monospacedDigit()
                Spacer()
                if day.date == todayKey,
                   let vs = vsYesterdayText {
                    Text(vs)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YangTheme.accent)
                }
            }
            Text(money(day.amount))
                .font(.system(size: 38, weight: .bold,
                              design: .rounded))
                .foregroundStyle(YangTheme.text)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 14) {
                Text("\(day.qty) 台")
                if day.orders > 0 {
                    Text("\(day.orders) 单")
                }
                if summary != nil {
                    Text("毛利 \(money(day.profit))")
                } else if day.qty > 0 {
                    Text("均价 \(money(day.amount / Double(day.qty)))")
                }
                if !day.note.isEmpty {
                    Text(day.note).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .font(.footnote)
            .foregroundStyle(YangTheme.secondary)
        }
        .padding(YangLayout.cardHorizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .leading)
        .glassCard(radius: YangLayout.radiusCard)
    }

    // MARK: 销售排名

    @ViewBuilder
    private var rankingSection: some View {
        if let summary {
            // 销售员排名: ranking_today / ranking_month.
            let ranking = rankingScope == 0
                ? summary.rankingToday : summary.rankingMonth
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    YangSectionTitle("销售排名")
                    Spacer()
                    ForEach(0..<2, id: \.self) { scope in
                        Button(scope == 0 ? "今日" : "本月") {
                            rankingScope = scope
                            YangAPI.haptic()
                        }
                        .font(.footnote.weight(
                            rankingScope == scope
                                ? .semibold : .medium))
                        .foregroundStyle(YangTheme.text)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .glassCapsule(
                            tint: rankingScope == scope
                                ? YangTheme.accent.opacity(0.20)
                                : nil)
                        .buttonStyle(.plain)
                    }
                }
                if ranking.isEmpty {
                    emptyText(rankingScope == 0
                              ? "今日还没有销售"
                              : "本月还没有销售")
                        .glassCard(radius: YangLayout.radiusCard)
                } else {
                    groupedRows(ranking.count) { index in
                        let row = ranking[index]
                        rankRow(
                            index: row.rank - 1,
                            name: row.salesperson,
                            detail: [
                                "手机 \(row.phoneQty) 台",
                                "共 \(row.qty) 台",
                                "\(row.orders) 单",
                                String(format: "占比 %.1f%%",
                                       row.share * 100),
                                "毛利 \(money(row.profit))",
                            ].joined(separator: " · "),
                            trailing: money(row.amount))
                    }
                }
            }
        } else if !store.inventory.isEmpty {
            // No server data yet: rank what local data can
            // prove — inventory retail value — and label it so.
            let ranked = store.inventory.sorted {
                Double($0.qty) * $0.price
                    > Double($1.qty) * $1.price
            }
            section("库存货值排名") {
                groupedRows(min(ranked.count, 5)) { index in
                    let item = ranked[index]
                    rankRow(
                        index: index,
                        name: [item.model, item.variant,
                               item.color]
                            .filter { !$0.isEmpty }
                            .joined(separator: " "),
                        detail: "\(item.qty) 台"
                            + (item.price > 0
                               ? " · 售价 \(money(item.price))"
                               : ""),
                        trailing: money(
                            Double(item.qty) * item.price))
                }
                Text("销售员排名等日报表分析后自动生成")
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
            }
        } else {
            section("销售排名") {
                emptyText("上传销售报表后自动生成销售员排名")
                    .glassCard(radius: YangLayout.radiusCard)
            }
        }
    }

    private func rankRow(index: Int, name: String,
                         detail: String,
                         trailing: String) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(index < 3
                                 ? YangTheme.accent
                                 : YangTheme.secondary)
                .monospacedDigit()
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.text)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, YangLayout.rowVertical)
    }

    // MARK: 本月明细

    private var monthDetailSection: some View {
        let days = monthDetailDays
        let visible = showAllMonthDetail
            ? days : Array(days.prefix(7))
        let items = showAllMonthItems
            ? monthSales : Array(monthSales.prefix(15))
        return storeSection(
            "本月明细 · \(summary?.month ?? monthPrefix)",
            add: summary == nil
                ? { form = .operation } as (() -> Void)? : nil) {
            metricCard([
                ("本月销售额", money(monthAmount)),
                ("本月销售台数", "\(monthQty) 台"),
                ("本月订单数",
                 summary.map { "\($0.monthAgg.orders) 单" }
                     ?? "—"),
                ("本月考核成本", money(monthCosts)),
                ("本月毛利", money(monthGross)
                    + (summary.map {
                        String(format: "（%.1f%%）",
                               $0.monthAgg.marginRate * 100)
                      } ?? "")),
            ])
            if days.isEmpty {
                emptyText("本月还没有销售记录")
            } else {
                groupedRows(visible.count) { index in
                    let day = visible[index]
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dayLabel(day.date)
                                .replacingOccurrences(
                                    of: "销售", with: ""))
                                .font(.subheadline
                                    .weight(.medium))
                                .foregroundStyle(YangTheme.text)
                            Text([day.orders > 0
                                  ? "\(day.orders) 单" : "",
                                  summary != nil
                                  ? "毛利 \(money(day.profit))"
                                  : day.note]
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "))
                                .font(.footnote)
                                .foregroundStyle(
                                    YangTheme.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text("\(day.qty) 台")
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                            .monospacedDigit()
                        Text(money(day.amount))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YangTheme.text)
                            .monospacedDigit()
                    }
                    .padding(.vertical, YangLayout.rowVertical)
                }
                if days.count > 7 {
                    Button(showAllMonthDetail
                           ? "收起"
                           : "展开全部 \(days.count) 天") {
                        withAnimation(YangMotion.quick) {
                            showAllMonthDetail.toggle()
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(YangTheme.accent)
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.plain)
                }
            }
            if summary != nil, !monthSales.isEmpty {
                // 销售明细行: GET /api/store/sales?scope=month
                // (newest first, capped at 500 rows).
                Text("销售明细 · 共 \(monthSalesTotal) 条"
                     + (monthSalesTotal > monthSales.count
                        ? "（显示最近 \(monthSales.count) 条）"
                        : ""))
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                groupedRows(items.count) { index in
                    let item = items[index]
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text([item.product, item.spec]
                                .filter { !$0.isEmpty }
                                .joined(separator: " "))
                                .font(.subheadline
                                    .weight(.medium))
                                .foregroundStyle(YangTheme.text)
                                .lineLimit(1)
                            Text([String(item.date.suffix(5)),
                                  item.time, item.salesperson,
                                  item.subCategory,
                                  item.qty != 1
                                  ? "×\(item.qty)" : "",
                                  item.status == "退款"
                                  ? "退款" : ""]
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "))
                                .font(.footnote)
                                .foregroundStyle(
                                    YangTheme.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(money(item.amount))
                                .font(.subheadline
                                    .weight(.semibold))
                                .foregroundStyle(YangTheme.text)
                                .monospacedDigit()
                            Text("毛利 \(money(item.profit))")
                                .font(.caption)
                                .foregroundStyle(
                                    YangTheme.secondary)
                                .monospacedDigit()
                        }
                    }
                    .padding(.vertical, YangLayout.rowVertical)
                }
                if monthSales.count > 15 {
                    Button(showAllMonthItems
                           ? "收起明细"
                           : "展开全部 \(monthSales.count) 条明细") {
                        withAnimation(YangMotion.quick) {
                            showAllMonthItems.toggle()
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(YangTheme.accent)
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.plain)
                }
            }
            if summary == nil, !store.operations.isEmpty {
                // Local fallback records stay editable here.
                groupedRows(store.operations.count) { index in
                    let item = store.operations[index]
                    storeRow(
                        title: item.date.isEmpty
                            ? "经营" : item.date,
                        detail: ["\(item.salesQty) 台", item.note]
                            .filter { !$0.isEmpty }
                            .joined(separator: " · "),
                        trailing: money(item.salesAmount),
                        delete: {
                            pendingDelete = .operation(index)
                        })
                }
            }
        }
    }

    // MARK: 库存

    private var inventorySection: some View {
        storeSection(
            "库存",
            add: summary == nil
                ? { form = .inventory } as (() -> Void)? : nil) {
            if let inventory = summary?.inventory {
                metricCard([
                    ("库存台数", "\(inventory.count) 台"),
                    ("库存成本总值", money(inventory.costTotal)),
                    ("最久库龄", "\(inventory.oldestDays) 天"),
                    ("分类数",
                     "\(inventory.byCategory.count) 类"),
                ])
                if inventory.count == 0 {
                    emptyText("暂无库存，上传库存明细表后自动生成")
                } else {
                    if !inventory.byCategory.isEmpty {
                        Text("按分类")
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                        groupedRows(
                            inventory.byCategory.count) { index in
                            let row = inventory.byCategory[index]
                            sliceRow(name: row.name,
                                     detail: "\(row.count) 台",
                                     trailing: money(row.cost))
                        }
                    }
                    if !inventory.ageBuckets.isEmpty {
                        Text("按库龄")
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                        groupedRows(
                            inventory.ageBuckets.count) { index in
                            let row = inventory.ageBuckets[index]
                            sliceRow(name: row.name,
                                     detail: "\(row.count) 台",
                                     trailing: money(row.cost))
                        }
                    }
                    if !inventory.topProducts.isEmpty {
                        Text("库存最多机型")
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                        groupedRows(min(
                            inventory.topProducts.count, 10)) {
                            index in
                            let row = inventory.topProducts[index]
                            sliceRow(
                                name: row.product,
                                detail: "\(row.count) 台 · 最久 "
                                    + "\(row.maxAgeDays) 天",
                                trailing: money(row.cost))
                        }
                    }
                }
            } else {
                metricCard([
                    ("库存总台数", "\(totalQty) 台"),
                    ("库存成本总值", money(inventoryCost)),
                    ("库存零售总值", money(inventoryRetail)),
                    ("低库存（≤2台）", "\(lowStock.count) 项"),
                ])
                if store.inventory.isEmpty {
                    emptyText("暂无库存")
                } else {
                    groupedRows(store.inventory.count) { index in
                        let item = store.inventory[index]
                        storeRow(
                            title: [item.model, item.variant,
                                    item.color]
                                .filter { !$0.isEmpty }
                                .joined(separator: " "),
                            detail: inventoryDetail(item),
                            trailing: "\(item.qty) 台",
                            delete: {
                                pendingDelete = .inventory(index)
                            })
                    }
                }
            }
        }
    }

    private func sliceRow(name: String, detail: String,
                          trailing: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(trailing)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.text)
                .monospacedDigit()
        }
        .padding(.vertical, YangLayout.rowVertical)
    }

    // MARK: 成本

    private var costSection: some View {
        storeSection(
            "成本",
            add: summary == nil
                ? { form = .cost } as (() -> Void)? : nil) {
            if let costs = costsData {
                // GET /api/store/costs: 成本表 + 本月销售成本.
                metricCard([
                    ("本月销售额", money(costs.salesMonthAmount)),
                    ("本月考核成本", money(costs.salesMonthCost)),
                    ("本月毛利", money(costs.salesMonthProfit)
                        + String(format: "（%.1f%%）",
                                 costs.marginRate * 100)),
                    ("库存成本总值",
                     money(costs.inventoryCostTotal)),
                    ("成本表条数", "\(costs.items.count) 条"),
                ])
                if costs.items.isEmpty {
                    emptyText("成本表为空，上传成本表后自动生成")
                } else {
                    let visible = showAllCosts
                        ? costs.items
                        : Array(costs.items.prefix(20))
                    groupedRows(visible.count) { index in
                        let item = visible[index]
                        sliceRow(
                            name: item.product,
                            detail: item.spec,
                            trailing: money(item.cost))
                    }
                    if costs.items.count > 20 {
                        Button(showAllCosts
                               ? "收起"
                               : "展开全部 \(costs.items.count) 条") {
                            withAnimation(YangMotion.quick) {
                                showAllCosts.toggle()
                            }
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(YangTheme.accent)
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.plain)
                    }
                }
            } else {
                metricCard([
                    ("本月成本", money(monthCosts)),
                    ("成本合计", money(totalCosts)),
                    ("累计销售额", money(totalSales)),
                    ("累计销售台数", "\(totalSalesQty) 台"),
                    ("毛利估算（销售额－成本）",
                     money(totalSales - totalCosts)),
                ])
                if store.costs.isEmpty {
                    emptyText("暂无成本记录")
                } else {
                    groupedRows(store.costs.count) { index in
                        let item = store.costs[index]
                        storeRow(
                            title: item.item,
                            detail: [item.date, item.note]
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "),
                            trailing: money(item.amount),
                            delete: {
                                pendingDelete = .cost(index)
                            })
                    }
                }
            }
        }
    }

    private func inventoryDetail(
        _ item: HonorStoreData.InventoryItem) -> String {
        var parts: [String] = []
        if item.cost > 0 { parts.append("成本 \(money(item.cost))") }
        if item.price > 0 { parts.append("售价 \(money(item.price))") }
        if item.qty <= 2 { parts.append("低库存") }
        if !item.note.isEmpty { parts.append(item.note) }
        return parts.joined(separator: " · ")
    }

    private func storeSection<Content: View>(
        _ title: String, add: (() -> Void)?,
        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                YangSectionTitle(title)
                Spacer()
                if let add {
                    Button(action: add) {
                        Image(systemName: "plus")
                            .font(.system(size: 13,
                                          weight: .semibold))
                            .foregroundStyle(YangTheme.text)
                            .frame(width: 30, height: 30)
                            .glassCapsule()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("新增\(title)")
                    .disabled(saving)
                }
            }
            content()
        }
    }

    private func groupedRows<Row: View>(
        _ count: Int,
        @ViewBuilder row: @escaping (Int) -> Row) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                row(index)
                if index < count - 1 {
                    YangRowDivider()
                }
            }
        }
        .yangGroupedCard()
    }

    private func storeRow(title: String, detail: String,
                          trailing: String,
                          delete: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(YangTheme.text)
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Text(trailing)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.text)
                .lineLimit(1)
            Button(action: delete) {
                Image(systemName: "trash")
                    .font(.footnote)
                    .foregroundStyle(YangTheme.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除")
            .disabled(saving)
        }
        .padding(.vertical, YangLayout.rowVertical)
    }

    // MARK: - 概览合计 (local fallback totals)

    private var totalQty: Int {
        store.inventory.reduce(0) { $0 + $1.qty }
    }
    private var inventoryCost: Double {
        store.inventory.reduce(0) { $0 + Double($1.qty) * $1.cost }
    }
    private var inventoryRetail: Double {
        store.inventory.reduce(0) { $0 + Double($1.qty) * $1.price }
    }
    private var lowStock: [HonorStoreData.InventoryItem] {
        store.inventory.filter { $0.qty <= 2 }
    }
    private var totalSalesQty: Int {
        store.operations.reduce(0) { $0 + $1.salesQty }
    }
    private var totalSales: Double {
        store.operations.reduce(0) { $0 + $1.salesAmount }
    }
    private var totalCosts: Double {
        store.costs.reduce(0) { $0 + $1.amount }
    }

    private func metricCard(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()),
                    id: \.offset) { index, row in
                HStack {
                    Text(row.0)
                        .font(.subheadline)
                        .foregroundStyle(YangTheme.secondary)
                    Spacer(minLength: 8)
                    Text(row.1)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(YangTheme.text)
                        .monospacedDigit()
                }
                .padding(.vertical, YangLayout.rowVertical)
                if index < rows.count - 1 {
                    YangRowDivider()
                }
            }
        }
        .yangGroupedCard()
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            YangSectionTitle(title)
            content()
        }
    }

    private func money(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits =
            value.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        let number = formatter.string(
            from: NSNumber(value: abs(value))) ?? "0"
        return (value < 0 ? "-¥" : "¥") + number
    }

    // MARK: - Forms

    @ViewBuilder
    private func formSheet(_ kind: FormKind) -> some View {
        switch kind {
        case .inventory:
            HonorInventoryForm { item in
                form = nil
                store.inventory.append(item)
                saveStore()
            } onCancel: { form = nil }
        case .operation:
            HonorOperationForm { item in
                form = nil
                store.operations.append(item)
                saveStore()
            } onCancel: { form = nil }
        case .cost:
            HonorCostForm { item in
                form = nil
                store.costs.append(item)
                saveStore()
            } onCancel: { form = nil }
        }
    }

    private func delete(_ pending: PendingDelete) {
        switch pending {
        case .inventory(let i) where store.inventory.indices.contains(i):
            store.inventory.remove(at: i)
        case .operation(let i) where store.operations.indices.contains(i):
            store.operations.remove(at: i)
        case .cost(let i) where store.costs.indices.contains(i):
            store.costs.remove(at: i)
        case .catalog(let id):
            deleteEntry(id)
            return
        default:
            return
        }
        saveStore()
    }

    // MARK: - Data

    @State private var applyGeneration = 0

    /// Local query: category filter or full-text search over
    /// the downloaded database. Instant, no network.
    /// 5.2: the scan (lowercasing every body) runs detached;
    /// a generation tag drops stale results when the query
    /// or category changed mid-scan.
    private func applyLocal() {
        applyGeneration += 1
        let generation = applyGeneration
        let snapshot = db
        let queryText = search
        let category = categoryID
        let filter = selectedFilter
        let favoriteIDs = prefs.favorites
        let recentIDs = prefs.recents
        let limit = visibleCount
        Task.detached(priority: .userInitiated) {
            let result = Self.query(
                db: snapshot, search: queryText,
                categoryID: category, selectedFilter: filter,
                favorites: favoriteIDs, recents: recentIDs,
                limit: limit)
            await MainActor.run {
                guard generation == applyGeneration else {
                    return
                }
                entries = result.entries
                totalEntries = result.total
            }
        }
    }

    private nonisolated static func query(
        db: HonorLocalDB?, search: String,
        categoryID: String, selectedFilter: String?,
        favorites: [String], recents: [String],
        limit: Int
    ) -> (entries: [HonorSummary], total: Int) {
        guard let db else { return ([], 0) }
        let query = search.trimmingCharacters(in: .whitespaces)
            .lowercased()
        func make(_ category: HonorCategory,
                  _ item: HonorItem) -> HonorSummary {
            HonorSummary(
                id: item.id, title: item.title,
                series: item.series, tags: item.tags,
                excerpt: String(item.body.prefix(120)),
                source: item.source, updated: item.updated,
                category: category.id,
                categoryName: category.name)
        }
        var hits: [HonorSummary] = []
        if query.isEmpty, categoryID == "home" {
            return ([], db.total)
        }
        if query.isEmpty,
           categoryID == "fav" || categoryID == "recent" {
            let ids = categoryID == "fav"
                ? favorites : recents
            hits = ids.compactMap { id in
                db.summary(id: id)
            }
        } else {
            for category in db.categories {
                if query.isEmpty, category.id != categoryID {
                    continue
                }
                for item in category.items {
                    if !query.isEmpty {
                        let haystack = (item.title + " "
                            + item.series + " "
                            + item.tags.joined(separator: " ")
                            + " " + item.body).lowercased()
                        guard haystack.contains(query)
                        else { continue }
                    } else if let filter = selectedFilter,
                              item.series != filter,
                              !item.tags.contains(filter) {
                        continue
                    }
                    hits.append(make(category, item))
                }
            }
        }
        return (Array(hits.prefix(limit)), hits.count)
    }

    private var syncStatusLine: some View {
        HStack(spacing: 6) {
            if syncing {
                ProgressView().tint(YangTheme.secondary)
                    .controlSize(.small)
                Text(db == nil ? "正在下载资料库到本地…"
                               : "正在同步更新…")
            } else if let db {
                Image(systemName: syncFailed
                      ? "wifi.slash" : "checkmark.circle")
                Text(syncFailed
                     ? "离线 · 本地资料 \(db.total) 条"
                     : "已同步 · 本地资料 \(db.total) 条"
                       + (db.syncedAtText.isEmpty
                          ? "" : " · \(db.syncedAtText)"))
            } else {
                Image(systemName: "wifi.slash")
                Text("尚未下载资料库，联网后自动同步")
            }
            Spacer()
        }
        .font(.footnote)
        .foregroundStyle(YangTheme.secondary)
    }

    /// Version check against the cloud database: unchanged
    /// costs ~100 bytes; changed downloads the new snapshot
    /// (gzip) into the local database. Runs on entry and on
    /// pull-to-refresh; browsing never waits for it.
    private func load(announce: Bool = true) async {
        // Serialize syncs: entry load + pull-refresh + the
        // reload after a save used to overlap and race the
        // local database. A call during a sync queues one
        // more pass instead of being dropped.
        if syncing {
            syncQueued = true
            return
        }
        syncing = true
        defer { syncing = false }
        repeat {
            syncQueued = false
            await syncOnce(announce: announce)
        } while syncQueued
    }

    private func syncOnce(announce: Bool) async {
        loading = db == nil
        defer { loading = false }
        do {
            let result = try await YangAPI.decode(
                HonorSyncResult.self,
                "/api/honor/sync?version=\(db?.version ?? "")",
                authorized: true)
            if !result.upToDate, let categories = result.categories {
                let hadLocal = db != nil
                let fresh = HonorLocalDB(
                    version: result.version,
                    syncedAt: Date().timeIntervalSince1970,
                    updatedAt: result.updatedAt,
                    note: result.note ?? "",
                    total: result.total,
                    categories: categories,
                    store: result.store ?? store,
                    lastUploadSummary: result.lastUpload?.summary)
                fresh.save()
                db = fresh
                store = fresh.store
                YangAPI.diag("honor_sync_done",
                             "total=\(fresh.total)")
                // Announce a genuinely new library once per
                // version — not after the owner's own save,
                // and not again on every re-entry.
                let alertedKey = "honor-alerted-version"
                if announce, hadLocal,
                   UserDefaults.standard.string(
                       forKey: alertedKey) != fresh.version {
                    UserDefaults.standard.set(
                        fresh.version, forKey: alertedKey)
                    var message = "已自动同步到本地：共 "
                        + "\(fresh.total) 条资料。"
                    if let last = result.lastUpload {
                        message += "\n最近上传分析：\(last.summary)"
                    }
                    updateAlert = message
                }
            } else if var current = db {
                current.syncedAt = Date().timeIntervalSince1970
                current.save()
                db = current
            }
            syncFailed = false
            loadFailed = false
            applyLocal()
        } catch {
            syncFailed = true
            loadFailed = db == nil
            YangAPI.diag("honor_sync_failed",
                         YangAPI.friendly(error))
            applyLocal()
        }
    }

    /// Live store backend + fresh local-store snapshot.
    /// Each endpoint is tolerant on its own: a failure
    /// keeps the last good data (or nil = local
    /// computation) and never blocks the page.
    ///   GET /api/store/summary?date=
    ///   GET /api/store/sales?scope=month&date=&limit=500
    ///   GET /api/store/costs?date=
    ///   GET /api/store/upload-link
    private func loadStore() async {
        guard !loadingStore else { return }
        loadingStore = true
        defer { loadingStore = false }
        if !saving,
           let fresh = try? await YangAPI.decode(
               HonorStoreData.self, "/api/honor/store",
               authorized: true) {
            store = fresh
            if var current = db {
                current.store = fresh
                current.save()
                db = current
            }
        }
        let date = todayKey
        do {
            let object = try await YangAPI.json(
                "/api/store/summary?date=\(date)",
                authorized: true)
            let parsed = HonorStoreSummary.parse(object)
            summary = parsed
            YangAPI.diag("honor_store_summary_loaded",
                         "today=\(parsed.today.amount) "
                         + "month=\(parsed.monthAgg.amount) "
                         + "inv=\(parsed.inventory.count)")
        } catch {
            YangAPI.diag("honor_store_summary_failed",
                         YangAPI.friendly(error))
        }
        if let object = try? await YangAPI.json(
            "/api/store/sales?scope=month&date=\(date)"
                + "&limit=500",
            authorized: true) {
            let parsed = HonorSaleItem.parseList(object)
            monthSales = parsed.items
            monthSalesTotal = parsed.total
            YangAPI.diag("honor_store_sales_loaded",
                         "total=\(parsed.total)")
        }
        if let object = try? await YangAPI.json(
            "/api/store/costs?date=\(date)",
            authorized: true) {
            costsData = HonorCostsData.parse(object)
            YangAPI.diag("honor_store_costs_loaded",
                         "items=\(costsData?.items.count ?? 0)")
        }
        if let url = try? await HonorFixedUpload.fetch() {
            fixedUploadURL = url
        }
    }

    private func loadMore() {
        guard entries.count < totalEntries else { return }
        visibleCount += 50
        applyLocal()
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            visibleCount = 50
            applyLocal()
        }
    }

    private func editEntry(_ entry: HonorSummary) async {
        entryForm = EditingEntry(
            categoryID: entry.category,
            item: db?.item(id: entry.id) ?? HonorItem(
                id: entry.id, title: entry.title,
                series: entry.series, tags: entry.tags,
                body: entry.excerpt, source: entry.source,
                updated: entry.updated))
    }

    private func saveEntry(_ item: HonorItem,
                           toCategory targetID: String) {
        guard !savingCatalog else { return }
        savingCatalog = true
        Task {
            defer { savingCatalog = false }
            do {
                // Upsert dedupes by category+title; delete the
                // old row first so title/category edits move.
                if db?.item(id: item.id) != nil
                    || entries.contains(
                        where: { $0.id == item.id }) {
                    _ = try await YangAPI.data(YangAPI.request(
                        "/api/honor/catalog/delete",
                        method: "POST",
                        body: ["ids": [item.id]],
                        authorized: true))
                }
                _ = try await YangAPI.data(YangAPI.request(
                    "/api/honor/catalog/items", method: "POST",
                    body: ["items": [[
                        "id": item.id, "category": targetID,
                        "title": item.title,
                        "series": item.series,
                        "tags": item.tags, "body": item.body,
                        "source": item.source,
                        "updated": item.updated]]],
                    authorized: true))
                toast.show("已保存到知识库")
                YangAPI.haptic()
                YangAPI.diag("honor_entry_saved", targetID)
                await load(announce: false)
            } catch {
                toast.show("保存失败：" + YangAPI.friendly(error))
                YangAPI.diag("honor_entry_save_failed",
                             YangAPI.friendly(error))
            }
        }
    }

    private func deleteEntry(_ id: String) {
        entries.removeAll { $0.id == id }
        totalEntries = max(0, totalEntries - 1)
        Task {
            do {
                _ = try await YangAPI.data(YangAPI.request(
                    "/api/honor/catalog/delete", method: "POST",
                    body: ["ids": [id]], authorized: true))
                toast.show("已删除")
                YangAPI.diag("honor_entry_deleted")
                await load(announce: false)
            } catch {
                toast.show("删除失败：" + YangAPI.friendly(error)
                           + "，正在重新读取")
                YangAPI.diag("honor_entry_delete_failed",
                             YangAPI.friendly(error))
                await load(announce: false)
            }
        }
    }

    private func saveStore() {
        guard !saving else { return }
        saving = true
        let snapshot = store
        Task {
            defer { saving = false }
            do {
                var request = YangAPI.request(
                    "/api/honor/store", method: "POST",
                    authorized: true)
                request.setValue("application/json",
                                 forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder()
                    .encode(snapshot)
                let data = try await YangAPI.data(request)
                store = try JSONDecoder().decode(
                    HonorStoreData.self, from: data)
                if var current = db {
                    current.store = store
                    current.save()
                    db = current
                }
                toast.show("已保存")
                YangAPI.haptic()
                YangAPI.diag("honor_store_saved")
                await loadStore()
            } catch {
                toast.show("保存失败：" + YangAPI.friendly(error)
                           + "，正在重新读取")
                YangAPI.diag("honor_store_save_failed",
                             YangAPI.friendly(error))
                await load(announce: false)
            }
        }
    }
}

// MARK: - Models

struct HonorCategory: Codable, Identifiable {
    var id: String
    var name: String
    var items: [HonorItem] = []

    init(id: String, name: String, items: [HonorItem] = []) {
        self.id = id
        self.name = name
        self.items = items
    }

    enum CodingKeys: String, CodingKey {
        case id, name, items
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decodeIfPresent(String.self, forKey: .id)
            ?? UUID().uuidString
        name = try box.decodeIfPresent(String.self, forKey: .name)
            ?? ""
        items = try box.decodeIfPresent(
            [HonorItem].self, forKey: .items) ?? []
    }
}

struct HonorItem: Codable, Identifiable {
    var id: String
    var title: String
    var series: String = ""
    var tags: [String] = []
    var body: String = ""
    var source: String = ""
    var updated: String = ""

    init(id: String = UUID().uuidString, title: String,
         series: String = "", tags: [String] = [],
         body: String = "", source: String = "",
         updated: String = "") {
        self.id = id
        self.title = title
        self.series = series
        self.tags = tags
        self.body = body
        self.source = source
        self.updated = updated
    }

    enum CodingKeys: String, CodingKey {
        case id, title, series, tags, body, source, updated
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decodeIfPresent(String.self, forKey: .id)
            ?? UUID().uuidString
        title = try box.decodeIfPresent(
            String.self, forKey: .title) ?? ""
        series = try box.decodeIfPresent(
            String.self, forKey: .series) ?? ""
        tags = try box.decodeIfPresent(
            [String].self, forKey: .tags) ?? []
        body = try box.decodeIfPresent(
            String.self, forKey: .body) ?? ""
        source = try box.decodeIfPresent(
            String.self, forKey: .source) ?? ""
        updated = try box.decodeIfPresent(
            String.self, forKey: .updated) ?? ""
    }
}

struct HonorCategoryMeta: Codable, Identifiable {
    var id: String
    var name: String
    var items: Int = 0
}

struct HonorSummary: Codable, Identifiable {
    var id: String
    var title: String
    var series: String = ""
    var tags: [String] = []
    var excerpt: String = ""
    var source: String = ""
    var updated: String = ""
    var category: String = ""
    var categoryName: String = ""
    enum CodingKeys: String, CodingKey {
        case id, title, series, tags, excerpt, source,
             updated, category
        case categoryName = "category_name"
    }
}

/// Local database: full catalog + store snapshot downloaded
/// from the cloud, kept in Application Support. First entry
/// downloads it whole; later entries version-check and only
/// re-download when the cloud changed. All browsing/search
/// reads this file, so it is instant and works offline.
struct HonorLocalDB: Codable {
    var version: String
    var syncedAt: Double
    var updatedAt: String
    var note: String
    var total: Int
    var categories: [HonorCategory]
    var store: HonorStoreData
    var lastUploadSummary: String? = nil

    private static let syncedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm"; return f
    }()

    var syncedAtText: String {
        guard syncedAt > 0 else { return "" }
        return Self.syncedFormatter.string(
            from: Date(timeIntervalSince1970: syncedAt))
    }

    func item(id: String) -> HonorItem? {
        Self.index(for: self)[id]?.item
    }

    func summary(id: String) -> HonorSummary? {
        guard let hit = Self.index(for: self)[id]
        else { return nil }
        return HonorSummary(
            id: hit.item.id, title: hit.item.title,
            series: hit.item.series, tags: hit.item.tags,
            excerpt: String(hit.item.body.prefix(120)),
            source: hit.item.source, updated: hit.item.updated,
            category: hit.category.id,
            categoryName: hit.category.name)
    }

    /// id -> (category, item) index, built once per
    /// database version (5.2: item(id:) used to linear-scan
    /// all ~800 entries for every row of every render).
    private struct Indexed {
        var category: HonorCategory
        var item: HonorItem
    }
    private static let indexLock = NSLock()
    private static var indexCache: (
        version: String, syncedAt: Double, total: Int,
        map: [String: Indexed])?

    private static func index(
        for db: HonorLocalDB) -> [String: Indexed] {
        indexLock.lock()
        defer { indexLock.unlock() }
        if let cache = indexCache,
           cache.version == db.version,
           cache.syncedAt == db.syncedAt,
           cache.total == db.total {
            return cache.map
        }
        var map: [String: Indexed] = [:]
        map.reserveCapacity(db.total)
        for category in db.categories {
            for item in category.items {
                map[item.id] = Indexed(
                    category: category, item: item)
            }
        }
        indexCache = (db.version, db.syncedAt, db.total, map)
        return map
    }

    private static var fileURL: URL? {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask).first?
            .appendingPathComponent("honor-db.json")
    }

    static func load() -> HonorLocalDB? {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL)
        else { return nil }
        return try? JSONDecoder().decode(
            HonorLocalDB.self, from: data)
    }

    /// Process-wide cached copy (5.2): entering the page
    /// used to read + decode the whole file twice on the
    /// main thread. `save()` refreshes the cache.
    private static let cacheLock = NSLock()
    private static var cache: HonorLocalDB??
    private static let saveQueue = DispatchQueue(
        label: "yang.honor-db", qos: .utility)

    static func cached() -> HonorLocalDB? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cache { return cache }
        let loaded = load()
        cache = loaded
        return loaded
    }

    func save() {
        Self.cacheLock.lock()
        Self.cache = self
        Self.cacheLock.unlock()
        // Encode + write off the main thread (5.2): the
        // whole catalog re-encoded synchronously on every
        // sync/store refresh, hitching the page.
        let snapshot = self
        Self.saveQueue.async {
            guard let fileURL = Self.fileURL,
                  let data = try? JSONEncoder().encode(snapshot)
            else { return }
            try? FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

struct HonorLastUpload: Codable {
    var kind: String = ""
    var filename: String = ""
    var summary: String = ""
    var at: Int = 0
}

struct HonorSyncResult: Codable {
    var upToDate: Bool
    var version: String
    var total: Int
    var updatedAt: String
    var note: String?
    var categories: [HonorCategory]?
    var store: HonorStoreData?
    var lastUpload: HonorLastUpload?
    enum CodingKeys: String, CodingKey {
        case upToDate = "up_to_date"
        case version, total, note, categories, store
        case updatedAt = "updated_at"
        case lastUpload = "last_upload"
    }
}

struct HonorStoreData: Codable {
    var inventory: [InventoryItem] = []
    var operations: [OperationItem] = []
    var costs: [CostItem] = []
    var updatedAt: Int = 0

    enum CodingKeys: String, CodingKey {
        case inventory, operations, costs
        case updatedAt = "updated_at"
    }

    struct InventoryItem: Codable {
        var model: String
        var variant: String
        var color: String
        var qty: Int
        var cost: Double
        var price: Double
        var note: String
    }

    struct OperationItem: Codable {
        var date: String
        var salesQty: Int
        var salesAmount: Double
        var note: String

        enum CodingKeys: String, CodingKey {
            case date
            case salesQty = "sales_qty"
            case salesAmount = "sales_amount"
            case note
        }
    }

    struct CostItem: Codable {
        var date: String
        var item: String
        var amount: Double
        var note: String
    }
}

// MARK: - Entry forms

private struct HonorFormShell<Content: View>: View {
    var title: String
    var canSave: Bool
    var onSave: () -> Void
    var onCancel: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            YangBackground()
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button("取消", action: onCancel)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .glassCapsule()
                        .buttonStyle(.plain)
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(YangTheme.text)
                    Spacer()
                    Button("保存", action: onSave)
                        .font(.subheadline.weight(.semibold))
                        .yangGlassButton(prominent: true)
                        .disabled(!canSave)
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.vertical, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        content()
                    }
                    .yangPageColumn()
                    .padding(.top, 4)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct HonorField: View {
    var label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            YangSectionTitle(label)
            TextField(label, text: $text)
                .font(.subheadline)
                .foregroundStyle(YangTheme.text)
                .keyboardType(keyboard)
                .autocorrectionDisabled(keyboard != .default)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassCard(radius: YangLayout.radiusRow)
        }
    }
}

private func honorToday() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: Date())
}

private func honorNumber(_ text: String) -> Double {
    Double(text.trimmingCharacters(in: .whitespaces)) ?? 0
}

private struct HonorInventoryForm: View {
    var onSave: (HonorStoreData.InventoryItem) -> Void
    var onCancel: () -> Void
    @State private var model = ""
    @State private var variant = ""
    @State private var color = ""
    @State private var qty = ""
    @State private var cost = ""
    @State private var price = ""
    @State private var note = ""

    var body: some View {
        HonorFormShell(
            title: "新增库存",
            canSave: !model.trimmingCharacters(
                in: .whitespaces).isEmpty,
            onSave: {
                onSave(.init(
                    model: model.trimmingCharacters(
                        in: .whitespaces),
                    variant: variant.trimmingCharacters(
                        in: .whitespaces),
                    color: color.trimmingCharacters(
                        in: .whitespaces),
                    qty: max(0, Int(honorNumber(qty))),
                    cost: max(0, honorNumber(cost)),
                    price: max(0, honorNumber(price)),
                    note: note.trimmingCharacters(
                        in: .whitespaces)))
            },
            onCancel: onCancel) {
            HonorField(label: "机型", text: $model)
            HonorField(label: "版本（如 12+256）", text: $variant)
            HonorField(label: "颜色", text: $color)
            HonorField(label: "数量（台）", text: $qty,
                       keyboard: .numberPad)
            HonorField(label: "进货成本（元/台）", text: $cost,
                       keyboard: .decimalPad)
            HonorField(label: "售价（元/台）", text: $price,
                       keyboard: .decimalPad)
            HonorField(label: "备注", text: $note)
        }
    }
}

private struct HonorOperationForm: View {
    var onSave: (HonorStoreData.OperationItem) -> Void
    var onCancel: () -> Void
    @State private var date = honorToday()
    @State private var salesQty = ""
    @State private var salesAmount = ""
    @State private var note = ""

    var body: some View {
        HonorFormShell(
            title: "新增经营记录", canSave: true,
            onSave: {
                onSave(.init(
                    date: date.trimmingCharacters(
                        in: .whitespaces),
                    salesQty: max(0, Int(honorNumber(salesQty))),
                    salesAmount: max(0, honorNumber(salesAmount)),
                    note: note.trimmingCharacters(
                        in: .whitespaces)))
            },
            onCancel: onCancel) {
            HonorField(label: "日期（yyyy-MM-dd）", text: $date)
            HonorField(label: "销售台数", text: $salesQty,
                       keyboard: .numberPad)
            HonorField(label: "销售额（元）", text: $salesAmount,
                       keyboard: .decimalPad)
            HonorField(label: "备注", text: $note)
        }
    }
}

private struct HonorCostForm: View {
    var onSave: (HonorStoreData.CostItem) -> Void
    var onCancel: () -> Void
    @State private var date = honorToday()
    @State private var item = ""
    @State private var amount = ""
    @State private var note = ""

    var body: some View {
        HonorFormShell(
            title: "新增成本",
            canSave: !item.trimmingCharacters(
                in: .whitespaces).isEmpty,
            onSave: {
                onSave(.init(
                    date: date.trimmingCharacters(
                        in: .whitespaces),
                    item: item.trimmingCharacters(
                        in: .whitespaces),
                    amount: max(0, honorNumber(amount)),
                    note: note.trimmingCharacters(
                        in: .whitespaces)))
            },
            onCancel: onCancel) {
            HonorField(label: "日期（yyyy-MM-dd）", text: $date)
            HonorField(label: "项目（如 房租/工资）", text: $item)
            HonorField(label: "金额（元）", text: $amount,
                       keyboard: .decimalPad)
            HonorField(label: "备注", text: $note)
        }
    }
}


// MARK: - Knowledge entry form (新增/编辑条目)

private struct HonorEntryForm: View {
    var categories: [HonorCategoryMeta]
    var initialCategoryID: String
    var item: HonorItem?
    var onSave: (String, HonorItem) -> Void
    var onCancel: () -> Void

    @State private var categoryID: String
    @State private var title: String
    @State private var series: String
    @State private var tags: String
    @State private var bodyText: String
    @State private var source: String

    init(categories: [HonorCategoryMeta],
         initialCategoryID: String,
         item: HonorItem?,
         onSave: @escaping (String, HonorItem) -> Void,
         onCancel: @escaping () -> Void) {
        self.categories = categories
        self.initialCategoryID = initialCategoryID
        self.item = item
        self.onSave = onSave
        self.onCancel = onCancel
        _categoryID = State(initialValue: initialCategoryID)
        _title = State(initialValue: item?.title ?? "")
        _series = State(initialValue: item?.series ?? "")
        _tags = State(initialValue:
            (item?.tags ?? []).joined(separator: " "))
        _bodyText = State(initialValue: item?.body ?? "")
        _source = State(initialValue: item?.source ?? "")
    }

    var body: some View {
        HonorFormShell(
            title: item == nil ? "新增条目" : "编辑条目",
            canSave: !title.trimmingCharacters(
                in: .whitespaces).isEmpty,
            onSave: {
                let tagList = tags
                    .split(whereSeparator: {
                        $0 == " " || $0 == "，" || $0 == ","
                            || $0 == "、"
                    })
                    .map(String.init)
                onSave(categoryID, HonorItem(
                    id: item?.id ?? UUID().uuidString,
                    title: title.trimmingCharacters(
                        in: .whitespaces),
                    series: series.trimmingCharacters(
                        in: .whitespaces),
                    tags: tagList,
                    body: bodyText.trimmingCharacters(
                        in: .whitespacesAndNewlines),
                    source: source.trimmingCharacters(
                        in: .whitespaces).isEmpty
                        ? "门店实战整理"
                        : source.trimmingCharacters(
                            in: .whitespaces),
                    updated: honorToday()))
            },
            onCancel: onCancel) {
            VStack(alignment: .leading, spacing: 6) {
                YangSectionTitle("分类")
                Picker("分类", selection: $categoryID) {
                    ForEach(categories) { category in
                        Text(category.name).tag(category.id)
                    }
                }
                .pickerStyle(.menu)
                .tint(YangTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .glassCard(radius: YangLayout.radiusRow)
            }
            HonorField(label: "标题", text: $title)
            HonorField(label: "系列（可空）", text: $series)
            HonorField(label: "标签（空格分隔）", text: $tags)
            VStack(alignment: .leading, spacing: 6) {
                YangSectionTitle("正文")
                TextEditor(text: $bodyText)
                    .font(.subheadline)
                    .foregroundStyle(YangTheme.text)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 180)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassCard(radius: YangLayout.radiusRow)
            }
            HonorField(label: "来源", text: $source)
        }
    }
}

/// Background sync: piggybacks on the existing BGAppRefresh
/// task so the local database is already current when the
/// owner opens 荣耀工作台. Version check only when unchanged.
enum HonorBackgroundSync {
    static func run() async {
        guard YangAPI.deviceToken != nil else { return }
        let current = HonorLocalDB.load()
        guard let result = try? await YangAPI.decode(
            HonorSyncResult.self,
            "/api/honor/sync?version=\(current?.version ?? "")",
            authorized: true),
            !result.upToDate,
            let categories = result.categories else { return }
        HonorLocalDB(
            version: result.version,
            syncedAt: Date().timeIntervalSince1970,
            updatedAt: result.updatedAt,
            note: result.note ?? "",
            total: result.total,
            categories: categories,
            store: result.store ?? current?.store
                ?? HonorStoreData(),
            lastUploadSummary: result.lastUpload?.summary).save()
    }
}


/// Live store backend models (5.1), parsed by hand from
/// JSON so missing fields degrade to zeros instead of
/// failing the whole page. Real contracts:
///   GET /api/store/summary?date=
///     {ok, date, month, updated_at,
///      sources: {sales: {count, range},
///                inventory: {count, snapshot_at},
///                costs: {count}},
///      today / month_agg: AGG {orders, lines, qty,
///        amount, cost, profit, margin_rate,
///        refunds: {lines, amount}, by_category, ...},
///      ranking_today / ranking_month:
///        [{rank, salesperson, orders, lines, qty,
///          phone_qty, amount, cost, profit,
///          margin_rate, share}],
///      inventory: {count, cost_total,
///        by_category: [{name, count, cost}],
///        age_buckets: [{name, count, cost}],
///        top_products: [{product, count, cost,
///                        max_age_days}],
///        oldest_days}}
///   GET /api/store/sales?scope=month
///     {ok, scope, from, to, total, summary: AGG,
///      items: [{date, time, product, spec, qty, amount,
///               cost, profit, category, sub_category,
///               type, salesperson, status, pay_method}]}
///   GET /api/store/costs
///     {ok, items: [{product, spec, cost}],
///      sales_month: {amount, cost, profit, margin_rate},
///      inventory_cost_total}
struct HonorAgg {
    var orders = 0
    var lines = 0
    var qty = 0
    var amount: Double = 0
    var cost: Double = 0
    var profit: Double = 0
    var marginRate: Double = 0

    static func parse(_ object: [String: Any]) -> HonorAgg {
        HonorAgg(
            orders: HonorJSON.int(object, "orders"),
            lines: HonorJSON.int(object, "lines"),
            qty: HonorJSON.int(object, "qty"),
            amount: HonorJSON.num(object, "amount"),
            cost: HonorJSON.num(object, "cost"),
            profit: HonorJSON.num(object, "profit"),
            marginRate: HonorJSON.num(object, "margin_rate"))
    }
}

struct HonorRank {
    var rank: Int
    var salesperson: String
    var orders: Int
    var qty: Int
    var phoneQty: Int
    var amount: Double
    var profit: Double
    var share: Double  // fraction 0...1

    static func parseList(_ rows: [[String: Any]])
        -> [HonorRank] {
        rows.enumerated().map { index, row in
            HonorRank(
                rank: max(1, HonorJSON.int(row, "rank",
                                           fallback: index + 1)),
                salesperson: {
                    let name = HonorJSON.str(row, "salesperson")
                    return name.isEmpty ? "未知" : name
                }(),
                orders: HonorJSON.int(row, "orders"),
                qty: HonorJSON.int(row, "qty"),
                phoneQty: HonorJSON.int(row, "phone_qty"),
                amount: HonorJSON.num(row, "amount"),
                profit: HonorJSON.num(row, "profit"),
                share: HonorJSON.num(row, "share"))
        }
    }
}

struct HonorInventorySummary {
    struct Slice {
        var name: String
        var count: Int
        var cost: Double
    }
    struct TopProduct {
        var product: String
        var count: Int
        var cost: Double
        var maxAgeDays: Int
    }
    var count = 0
    var costTotal: Double = 0
    var byCategory: [Slice] = []
    var ageBuckets: [Slice] = []
    var topProducts: [TopProduct] = []
    var oldestDays = 0

    static func parse(_ object: [String: Any])
        -> HonorInventorySummary {
        func slices(_ key: String) -> [Slice] {
            HonorJSON.arr(object, key).map { row in
                Slice(name: HonorJSON.str(row, "name"),
                      count: HonorJSON.int(row, "count"),
                      cost: HonorJSON.num(row, "cost"))
            }
        }
        return HonorInventorySummary(
            count: HonorJSON.int(object, "count"),
            costTotal: HonorJSON.num(object, "cost_total"),
            byCategory: slices("by_category"),
            ageBuckets: slices("age_buckets"),
            topProducts: HonorJSON.arr(
                object, "top_products").map { row in
                TopProduct(
                    product: HonorJSON.str(row, "product"),
                    count: HonorJSON.int(row, "count"),
                    cost: HonorJSON.num(row, "cost"),
                    maxAgeDays: HonorJSON.int(
                        row, "max_age_days"))
            },
            oldestDays: HonorJSON.int(object, "oldest_days"))
    }
}

struct HonorStoreSummary {
    var date = ""
    var month = ""
    var today = HonorAgg()
    var monthAgg = HonorAgg()
    var rankingToday: [HonorRank] = []
    var rankingMonth: [HonorRank] = []
    var inventory = HonorInventorySummary()
    var salesCount = 0
    var salesRange: [String] = []
    var costsCount = 0

    var sourcesText: String {
        var parts = ["销售数据 \(salesCount) 条"]
        if salesRange.count == 2 {
            parts[0] += "（\(salesRange[0]) ~ \(salesRange[1])）"
        }
        parts.append("库存 \(inventory.count) 台")
        parts.append("成本表 \(costsCount) 条")
        return parts.joined(separator: " · ")
    }

    static func parse(_ object: [String: Any])
        -> HonorStoreSummary {
        let sources = HonorJSON.dict(object, "sources")
        let sales = HonorJSON.dict(sources, "sales")
        let costs = HonorJSON.dict(sources, "costs")
        return HonorStoreSummary(
            date: HonorJSON.str(object, "date"),
            month: HonorJSON.str(object, "month"),
            today: HonorAgg.parse(
                HonorJSON.dict(object, "today")),
            monthAgg: HonorAgg.parse(
                HonorJSON.dict(object, "month_agg")),
            rankingToday: HonorRank.parseList(
                HonorJSON.arr(object, "ranking_today")),
            rankingMonth: HonorRank.parseList(
                HonorJSON.arr(object, "ranking_month")),
            inventory: HonorInventorySummary.parse(
                HonorJSON.dict(object, "inventory")),
            salesCount: HonorJSON.int(sales, "count"),
            salesRange: (sales["range"] as? [Any] ?? [])
                .compactMap { $0 as? String },
            costsCount: HonorJSON.int(costs, "count"))
    }
}

struct HonorSaleItem: Identifiable {
    var id: String
    var date: String
    var time: String
    var order: String
    var product: String
    var spec: String
    var qty: Int
    var amount: Double
    var profit: Double
    var subCategory: String
    var salesperson: String
    var status: String

    static func parseList(_ object: [String: Any])
        -> (total: Int, items: [HonorSaleItem]) {
        let items = HonorJSON.arr(object, "items")
            .enumerated().map { index, row in
                HonorSaleItem(
                    id: {
                        let raw = HonorJSON.str(row, "id")
                        return raw.isEmpty
                            ? "row-\(index)" : raw
                    }(),
                    date: HonorJSON.str(row, "date"),
                    time: HonorJSON.str(row, "time"),
                    order: HonorJSON.str(row, "order"),
                    product: HonorJSON.str(row, "product"),
                    spec: HonorJSON.str(row, "spec"),
                    qty: HonorJSON.int(row, "qty"),
                    amount: HonorJSON.num(row, "amount"),
                    profit: HonorJSON.num(row, "profit"),
                    subCategory: HonorJSON.str(
                        row, "sub_category"),
                    salesperson: HonorJSON.str(
                        row, "salesperson"),
                    status: HonorJSON.str(row, "status"))
            }
        return (HonorJSON.int(object, "total",
                              fallback: items.count), items)
    }
}

struct HonorCostsData {
    struct Item {
        var product: String
        var spec: String
        var cost: Double
    }
    var items: [Item] = []
    var salesMonthAmount: Double = 0
    var salesMonthCost: Double = 0
    var salesMonthProfit: Double = 0
    var marginRate: Double = 0
    var inventoryCostTotal: Double = 0

    static func parse(_ object: [String: Any])
        -> HonorCostsData {
        let month = HonorJSON.dict(object, "sales_month")
        return HonorCostsData(
            items: HonorJSON.arr(object, "items").map { row in
                Item(product: HonorJSON.str(row, "product"),
                     spec: HonorJSON.str(row, "spec"),
                     cost: HonorJSON.num(row, "cost"))
            },
            salesMonthAmount: HonorJSON.num(month, "amount"),
            salesMonthCost: HonorJSON.num(month, "cost"),
            salesMonthProfit: HonorJSON.num(month, "profit"),
            marginRate: HonorJSON.num(month, "margin_rate"),
            inventoryCostTotal: HonorJSON.num(
                object, "inventory_cost_total"))
    }
}

/// Tolerant JSON field reads for the store backend.
enum HonorJSON {
    static func dict(_ object: [String: Any], _ key: String)
        -> [String: Any] {
        object[key] as? [String: Any] ?? [:]
    }
    static func arr(_ object: [String: Any], _ key: String)
        -> [[String: Any]] {
        object[key] as? [[String: Any]] ?? []
    }
    static func str(_ object: [String: Any], _ key: String)
        -> String {
        if let value = object[key] as? String { return value }
        if let value = object[key] as? NSNumber {
            return value.stringValue
        }
        return ""
    }
    static func num(_ object: [String: Any], _ key: String)
        -> Double {
        if let value = object[key] as? NSNumber {
            return value.doubleValue
        }
        if let value = object[key] as? String {
            return Double(value.replacingOccurrences(
                of: ",", with: "")) ?? 0
        }
        return 0
    }
    static func int(_ object: [String: Any], _ key: String,
                    fallback: Int = 0) -> Int {
        object[key] == nil
            ? fallback : Int(num(object, key).rounded())
    }
}

/// The fixed 专属上传链接: one permanent link for the owner,
/// read (never generated) from GET /api/store/upload-link
/// and cached on-device so it displays instantly/offline.
/// No temporary-link generation anywhere in the app.
enum HonorFixedUpload {
    private static let key = "honor-fixed-upload-url"

    static var cached: String? {
        let value = UserDefaults.standard.string(forKey: key)
        return (value?.isEmpty == false) ? value : nil
    }

    static func cache(_ url: String) {
        guard url.hasPrefix("http") else { return }
        UserDefaults.standard.set(url, forKey: key)
    }

    /// Real contract: GET /api/store/upload-link
    /// -> {url, fixed}. Extra aliases tolerated.
    static func fetch() async throws -> String? {
        let object = try await YangAPI.json(
            "/api/store/upload-link", authorized: true)
        for field in ["url", "upload_url",
                      "fixed_upload_url", "link"] {
            if let value = object[field] as? String,
               value.hasPrefix("http") {
                cache(value)
                return value
            }
        }
        return nil
    }
}

/// 专属上传链接: the owner's one fixed link (display /
/// copy / share — never generated, never expiring here),
/// plus 日报表产出 (GET /api/store/daily.xlsx download,
/// then share the file). Uploaded spreadsheets are
/// analyzed server-side and flow back through the store
/// summary; producing a daily report refreshes it.
private struct HonorUploadSheet: View {
    var lastUpload: String?
    var initialURL: String?
    var onReportProduced: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var link: String?
    @State private var loadingLink = false
    @State private var linkFailed = false
    @State private var copied = false
    @State private var producing = false
    @State private var reportResult: String?
    @State private var reportFileURL: URL?
    @State private var reportFailed: String?

    var body: some View {
        ZStack {
            YangBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("专属上传链接")
                            .font(.headline)
                            .foregroundStyle(YangTheme.text)
                        Spacer()
                        Button("完成") { dismiss() }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(YangTheme.secondary)
                            .buttonStyle(.plain)
                    }
                    Text("这是你的固定链接，不用每次生成。在电脑浏览器打开它，拖拽上传、点击选择、或粘贴下载链接抓取；表格自动分析入库（库存/经营/成本），文档自动入知识库。")
                        .font(.subheadline)
                        .foregroundStyle(YangTheme.secondary)
                        .lineSpacing(3)
                    linkBlock
                    Divider().overlay(YangTheme.divider)
                    reportBlock
                    if let lastUpload, !lastUpload.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            YangSectionTitle("最近上传分析")
                            Text(lastUpload)
                                .font(.subheadline)
                                .foregroundStyle(YangTheme.text)
                                .lineSpacing(3)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity,
                               alignment: .leading)
                        .glassCard(radius: YangLayout.radiusRow)
                    }
                }
                .padding(YangLayout.margin)
            }
            .scrollIndicators(.hidden)
        }
        .presentationDetents([.medium, .large])
        .task { await loadLink() }
    }

    @ViewBuilder
    private var linkBlock: some View {
        if let link {
            Text(link)
                .font(.footnote)
                .foregroundStyle(YangTheme.text)
                .textSelection(.enabled)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(radius: YangLayout.radiusRow)
            HStack(spacing: 10) {
                Button(copied ? "已复制" : "复制固定链接") {
                    UIPasteboard.general.string = link
                    copied = true
                    YangAPI.haptic()
                }
                .font(.subheadline.weight(.semibold))
                .yangGlassButton(prominent: true)
                ShareLink(item: link) {
                    Text("分享")
                        .font(.subheadline.weight(.semibold))
                }
                .yangGlassButton()
            }
        } else if loadingLink {
            HStack(spacing: 8) {
                ProgressView().tint(YangTheme.secondary)
                Text("正在读取固定链接…")
                    .font(.subheadline)
                    .foregroundStyle(YangTheme.secondary)
            }
            .padding(.vertical, 8)
        } else {
            Text(linkFailed
                 ? "固定链接读取失败（服务器还没开通或网络异常），稍后重试"
                 : "还没有固定链接")
                .font(.subheadline)
                .foregroundStyle(YangTheme.secondary)
            Button("重新读取") {
                Task { await loadLink(force: true) }
            }
            .font(.subheadline.weight(.semibold))
            .yangGlassButton(prominent: true)
        }
    }

    @ViewBuilder
    private var reportBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            YangSectionTitle("日报表")
            Text("按今天（\(honorToday())）的门店数据产出日报表，产出后经营概览自动刷新。")
                .font(.subheadline)
                .foregroundStyle(YangTheme.secondary)
                .lineSpacing(3)
            Button(producing ? "产出中…" : "产出今日日报表") {
                produceReport()
            }
            .font(.subheadline.weight(.semibold))
            .yangGlassButton(prominent: true)
            .disabled(producing)
            if let reportResult, !reportResult.isEmpty {
                Text(reportResult)
                    .font(.subheadline)
                    .foregroundStyle(YangTheme.text)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(14)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
                    .glassCard(radius: YangLayout.radiusRow)
            }
            if let reportFileURL {
                HStack(spacing: 10) {
                    ShareLink(item: reportFileURL) {
                        Text("分享日报表文件")
                            .font(.subheadline.weight(.semibold))
                    }
                    .yangGlassButton(prominent: true)
                }
            }
            if let reportFailed {
                Text(reportFailed)
                    .font(.footnote)
                    .foregroundStyle(YangTheme.accent)
            }
        }
    }

    private func loadLink(force: Bool = false) async {
        if link == nil {
            link = initialURL ?? HonorFixedUpload.cached
            if let link { HonorFixedUpload.cache(link) }
        }
        guard force || link == nil else { return }
        loadingLink = true
        linkFailed = false
        defer { loadingLink = false }
        do {
            if let fetched = try await HonorFixedUpload.fetch() {
                link = fetched
                copied = false
                YangAPI.diag("honor_fixed_upload_loaded")
            } else if link == nil {
                linkFailed = true
            }
        } catch {
            // Keep showing the cached fixed link offline;
            // only a never-seen link surfaces the failure.
            if link == nil { linkFailed = true }
            YangAPI.diag("honor_fixed_upload_failed",
                         YangAPI.friendly(error))
        }
    }

    /// GET /api/store/daily.xlsx?date= — download the
    /// generated 日报表 xlsx to a temp file, then offer it
    /// through the system share sheet.
    private func produceReport() {
        guard !producing else { return }
        producing = true
        reportFailed = nil
        reportFileURL = nil
        Task {
            defer { producing = false }
            do {
                let date = honorToday()
                let data = try await YangAPI.data(
                    YangAPI.request(
                        "/api/store/daily.xlsx?date=\(date)",
                        authorized: true))
                let parts = date.split(separator: "-")
                let name = parts.count == 3
                    ? "日报量统计表"
                        + "\(Int(parts[1]) ?? 0)月"
                        + "\(Int(parts[2]) ?? 0)日.xlsx"
                    : "日报表\(date).xlsx"
                let url = FileManager.default
                    .temporaryDirectory
                    .appendingPathComponent(name)
                try data.write(to: url, options: .atomic)
                reportFileURL = url
                reportResult = "日报表已产出：\(name)"
                    + "（\(data.count / 1024) KB），点下面分享"
                YangAPI.haptic()
                YangAPI.diag("honor_daily_report_done",
                             "bytes=\(data.count)")
                onReportProduced()
            } catch {
                reportFailed = "日报表产出失败："
                    + YangAPI.friendly(error)
                    + "，稍后重试"
                YangAPI.diag("honor_daily_report_failed",
                             YangAPI.friendly(error))
            }
        }
    }
}

/// 浏览偏好: 收藏 / 最近看过 / 常用分类, 只存本机.
struct HonorPrefs: Codable {
    var favorites: [String] = []
    var recents: [String] = []
    var categoryOpens: [String: Int] = [:]

    private static let key = "honor-prefs-v1"

    static func load() -> HonorPrefs {
        guard let data = UserDefaults.standard.data(forKey: key),
              let prefs = try? JSONDecoder().decode(
                HonorPrefs.self, from: data)
        else { return HonorPrefs() }
        return prefs
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// 条目详情: 全文 + 收藏/编辑/删除, 列表只放摘要.
private struct HonorEntryDetail: View {
    var entry: HonorSummary
    var text: String
    var isFavorite: Bool
    var onFavorite: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var favorite: Bool

    init(entry: HonorSummary, text: String, isFavorite: Bool,
         onFavorite: @escaping () -> Void,
         onEdit: @escaping () -> Void,
         onDelete: @escaping () -> Void) {
        self.entry = entry
        self.text = text
        self.isFavorite = isFavorite
        self.onFavorite = onFavorite
        self.onEdit = onEdit
        self.onDelete = onDelete
        _favorite = State(initialValue: isFavorite)
    }

    var body: some View {
        ZStack {
            YangBackground()
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button("关闭") { dismiss() }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .glassCapsule()
                        .buttonStyle(.plain)
                    Spacer()
                    Button {
                        favorite.toggle()
                        onFavorite()
                    } label: {
                        Image(systemName: favorite
                              ? "star.fill" : "star")
                            .font(.system(size: 15,
                                          weight: .medium))
                            .foregroundStyle(favorite
                                ? YangTheme.accent
                                : YangTheme.text)
                            .frame(width: 38, height: 38)
                            .glassCapsule()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(favorite ? "取消收藏" : "收藏")
                    Button(action: onEdit) {
                        Image(systemName: "pencil")
                            .font(.system(size: 14,
                                          weight: .medium))
                            .foregroundStyle(YangTheme.text)
                            .frame(width: 38, height: 38)
                            .glassCapsule()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("编辑条目")
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 14,
                                          weight: .medium))
                            .foregroundStyle(YangTheme.secondary)
                            .frame(width: 38, height: 38)
                            .glassCapsule()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("删除条目")
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.vertical, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(entry.title)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(YangTheme.text)
                        let meta = ([entry.categoryName,
                                     entry.series] + entry.tags)
                            .filter { !$0.isEmpty }
                            .joined(separator: " · ")
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(YangTheme.accent)
                        }
                        if !text.isEmpty {
                            Text(text)
                                .font(.subheadline)
                                .foregroundStyle(YangTheme.text)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                        }
                        let source = [entry.source,
                            entry.updated.isEmpty
                                ? "" : "更新 \(entry.updated)"]
                            .filter { !$0.isEmpty }
                            .joined(separator: " · ")
                        if !source.isEmpty {
                            Text("来源：" + source)
                                .font(.caption2)
                                .foregroundStyle(
                                    YangTheme.secondary)
                        }
                    }
                    .yangPageColumn()
                    .padding(.top, 4)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}
