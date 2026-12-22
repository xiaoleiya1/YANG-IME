import SwiftUI

// MARK: - Model

struct LedgerEntry: Codable, Identifiable, Equatable {
    var id: String
    var type: String          // "expense" | "income"
    var amount: Double        // yuan, > 0
    var category: String
    var note: String
    var at: Double            // epoch seconds
    var date: Date { Date(timeIntervalSince1970: at) }
}

struct LedgerData: Codable {
    var entries: [LedgerEntry] = []
    var expenseCategories: [String] = LedgerData.defaultExpense
    var incomeCategories: [String] = LedgerData.defaultIncome
    var updatedAt: Double = 0
    static let defaultExpense = ["餐饮", "交通", "购物", "居住",
                                 "娱乐", "医疗", "学习", "通讯",
                                 "人情", "其他"]
    static let defaultIncome = ["工资", "奖金", "副业", "理财",
                                "红包", "其他"]
    enum CodingKeys: String, CodingKey {
        case entries
        case expenseCategories = "expense_categories"
        case incomeCategories = "income_categories"
        case updatedAt = "updated_at"
    }
}

/// Server is the source of truth; a local cache renders instantly
/// and offline adds queue up and sync on next open.
@MainActor
final class LedgerStore: ObservableObject {
    static let shared = LedgerStore()
    @Published var data = LedgerData()
    @Published var syncing = false
    @Published var message: String?
    private let cacheKey = "yang-ledger-cache"
    private let pendingKey = "yang-ledger-pending"

    /// Deep-link / shortcut add waiting for the page to appear.
    static var pendingAdd: [String: String]?

    init() {
        if let raw = UserDefaults.standard.data(forKey: cacheKey),
           let cached = try? JSONDecoder().decode(LedgerData.self,
                                                  from: raw) {
            data = cached
        }
    }

    private func cache() {
        if let raw = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(raw, forKey: cacheKey)
        }
    }

    func refresh() async {
        syncing = true
        defer { syncing = false }
        await flushPending()
        do {
            let fresh = try await YangAPI.decode(
                LedgerData.self, "/api/accounting", authorized: true)
            data = fresh
            cache()
        } catch {
            YangAPI.diag("accounting_load_failed",
                         YangAPI.friendly(error))
            // Cache stays on screen; only say so if empty,
            // otherwise the stale numbers look current.
            message = data.entries.isEmpty
                ? "加载失败：" + YangAPI.friendly(error)
                    + "，下拉重试"
                : "同步失败，显示的是本地记录"
        }
    }

    @discardableResult
    func add(type: String, amount: Double, category: String,
             note: String, at: Date = Date()) async -> Bool {
        let entry = LedgerEntry(
            id: UUID().uuidString, type: type, amount: amount,
            category: category, note: note,
            at: at.timeIntervalSince1970)
        data.entries.insert(entry, at: 0)
        data.entries.sort { $0.at > $1.at }
        cache()
        let body: [String: Any] = ["id" : entry.id, "type" : type,
                                   "amount" : amount,
                                   "category" : category,
                                   "note" : note, "at" : entry.at]
        do {
            _ = try await YangAPI.json("/api/accounting/add",
                                       method: "POST", body: body,
                                       authorized: true)
            message = type == "income" ? "已记收入" : "已记支出"
            YangAPI.diag("accounting_add_done", type)
            return true
        } catch {
            queuePending(body)
            message = "已记本地，联网后同步"
            YangAPI.diag("accounting_add_queued",
                         type + " " + YangAPI.friendly(error))
            return true
        }
    }

    func delete(_ entry: LedgerEntry) async {
        data.entries.removeAll { $0.id == entry.id }
        cache()
        // Offline-added entries sit in the pending queue;
        // deleting one must drop it there too, or the next
        // flush re-adds it on the server and it resurrects.
        var pending = UserDefaults.standard.array(
            forKey: pendingKey) as? [[String: Any]] ?? []
        let before = pending.count
        pending.removeAll {
            ($0["id"] as? String) == entry.id
        }
        if pending.count != before {
            UserDefaults.standard.set(pending,
                                      forKey: pendingKey)
            message = "已删除"
            return
        }
        do {
            _ = try await YangAPI.json("/api/accounting/delete",
                                       method: "POST",
                                       body: ["id" : entry.id],
                                       authorized: true)
            message = "已删除"
        } catch {
            // Not silent: the server still has it and the
            // next refresh brings it back.
            message = "删除未同步，联网后下拉刷新再删"
            YangAPI.diag("accounting_delete_failed",
                         YangAPI.friendly(error))
        }
    }

    func saveCategories(expense: [String], income: [String]) async {
        data.expenseCategories = expense
        data.incomeCategories = income
        cache()
        do {
            _ = try await YangAPI.json(
                "/api/accounting/categories", method: "POST",
                body: ["expense_categories" : expense,
                       "income_categories" : income],
                authorized: true)
        } catch {
            message = "分类未同步，联网后重新保存"
            YangAPI.diag("accounting_categories_failed",
                         YangAPI.friendly(error))
        }
    }

    private func queuePending(_ body: [String: Any]) {
        var list = UserDefaults.standard.array(forKey: pendingKey)
            as? [[String: Any]] ?? []
        list.append(body)
        UserDefaults.standard.set(list, forKey: pendingKey)
    }

    private func flushPending() async {
        let list = UserDefaults.standard.array(forKey: pendingKey)
            as? [[String: Any]] ?? []
        guard !list.isEmpty else { return }
        var left: [[String: Any]] = []
        for body in list {
            do {
                _ = try await YangAPI.json("/api/accounting/add",
                                           method: "POST", body: body,
                                           authorized: true)
            } catch { left.append(body) }
        }
        UserDefaults.standard.set(left, forKey: pendingKey)
        if left.count < list.count {
            YangAPI.diag("accounting_pending_flushed",
                         "sent=\(list.count - left.count) "
                         + "left=\(left.count)")
        } else if !left.isEmpty {
            YangAPI.diag("accounting_pending_stuck",
                         "left=\(left.count)")
        }
    }

    /// Handle <scheme>://accounting/add?type=&amount=&category=&note=
    /// (yang:// in full, yangaccounting:// in the single).
    func handlePendingAdd() async {
        guard let p = Self.pendingAdd else { return }
        Self.pendingAdd = nil
        let type = p["type"] == "income" ? "income" : "expense"
        guard let amount = Double(p["amount"] ?? ""), amount > 0
        else { return }
        let cats = type == "income" ? data.incomeCategories
                                    : data.expenseCategories
        let category = (p["category"]?.isEmpty == false)
            ? p["category"]! : (cats.first ?? "其他")
        await add(type: type, amount: amount, category: category,
                  note: p["note"] ?? "")
    }
}

// MARK: - Page

struct AccountingView: View {
    /// Full app passes onBack; the accounting single is a
    /// root page: no back, gear opens its own settings.
    /// Month chevrons and sheet dismissals are internal.
    var onBack: (() -> Void)? = nil
    var onOpenSettings: () -> Void = {}
    @ObservedObject private var store = LedgerStore.shared
    @State private var showAdd = false
    @State private var addType = "expense"
    @State private var summaryPage = 0
    @State private var showCategories = false
    @State private var month = Date()
    /// 月预算只存本机（蓝图：设置里的预算）；0 = 未设，
    /// 主页不占位。单体与全功能共用此页，键相同，但
    /// 两个 App 容器独立，各自记各自的。
    @AppStorage("yang-accounting-budget")
    private var budget: Double = 0

    private var monthEntries: [LedgerEntry] {
        let cal = Calendar.current
        return store.data.entries.filter {
            cal.isDate($0.date, equalTo: month, toGranularity: .month)
        }
    }
    private var income: Double {
        monthEntries.filter { $0.type == "income" }
            .reduce(0) { $0 + $1.amount }
    }
    private var expense: Double {
        monthEntries.filter { $0.type != "income" }
            .reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: YangLayout.gap) {
                    header
                    quoteCard
                    summaryCard
                    insightCard
                    weekBars
                    categoryBars
                    list
                    shortcutHelp
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.bottom, 110)
            }
            .refreshable { await store.refresh() }
            addButton
        }
        .task {
            await store.refresh()
            await store.handlePendingAdd()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .yangOpenURL)) { _ in
            Task { await store.handlePendingAdd() }
        }
        .sheet(isPresented: $showAdd) {
            QuickAddView(store: store, initialType: addType) { showAdd = false }
                .yangThemeScheme()
        }
        .sheet(isPresented: $showCategories) {
            CategoryManageView(store: store) { showCategories = false }
                .yangThemeScheme()
        }
        .overlay(alignment: .top) {
            if let message = store.message {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 8)
                    .task(id: message) {
                        // id: a newer message restarts the
                        // timer instead of being cleared early
                        // by the previous message's sleep.
                        try? await Task.sleep(
                            nanoseconds: message.contains("失败")
                                || message.contains("未同步")
                                ? 3_600_000_000 : 1_800_000_000)
                        if store.message == message {
                            store.message = nil
                        }
                    }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let onBack {
                Button {
                    YangAPI.haptic()
                    onBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15,
                                      weight: .semibold))
                        .frame(width: 38, height: 38)
                        .glassCapsule()
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
            }
            Text("记账").font(.title2.weight(.bold))
            if store.syncing {
                ProgressView().controlSize(.small)
            }
            Spacer()
            Button {
                YangAPI.haptic()
                showCategories = true
            } label: {
                Image(systemName: "tag")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 38, height: 38)
                    .glassCapsule()
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("分类、预算与导出")
            settingsButton
        }
        .foregroundStyle(YangTheme.text)
        .padding(.top, 12)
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

    private var todayEntries: [LedgerEntry] {
        store.data.entries.filter {
            Calendar.current.isDateInToday($0.date) }
    }
    private func sum(_ entries: [LedgerEntry], _ type: String) -> Double {
        entries.filter { $0.type == type }.reduce(0) { $0 + $1.amount }
    }
    private var summaryCard: some View {
        TabView(selection: $summaryPage) {
            summaryPageView(title: "今天",
                            income: sum(todayEntries, "income"),
                            expense: sum(todayEntries, "expense"))
                .tag(0)
            summaryPageView(title: monthText, income: income,
                            expense: expense, monthNav: true)
                .tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .frame(height: budget > 0 ? 182 : 150)
    }
    private func summaryPageView(title: String, income: Double,
                                 expense: Double,
                                 monthNav: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if monthNav {
                    Button { shiftMonth(-1) } label: {
                        Image(systemName: "chevron.left") }
                }
                Text(title).font(.headline)
                if monthNav {
                    Button { shiftMonth(1) } label: {
                        Image(systemName: "chevron.right") }
                }
                Spacer()
                Text("结余 \(money(income - expense))")
                    .font(.headline)
                    .foregroundStyle(income >= expense
                                     ? YangTheme.accent : .red)
            }
            HStack(spacing: 12) {
                stat("收入", income, YangTheme.accent)
                stat("支出", expense, YangTheme.text)
            }
            if monthNav, budget > 0 {
                budgetProgress
            }
            Spacer(minLength: 18)
        }
        .padding(18)
        .glassCard(radius: YangLayout.radiusHero)
        .padding(.horizontal, 2)
    }

    /// 本月预算进度（只在设了预算时出现，点它进
    /// 分类/预算 sheet 改）。超支说人话，不只变色。
    private var budgetProgress: some View {
        let ratio = budget > 0 ? expense / budget : 0
        let over = expense > budget
        return Button {
            YangAPI.haptic()
            showCategories = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("本月预算 \(money(budget))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YangTheme.secondary)
                    Spacer(minLength: 0)
                    Text(over
                         ? "已超 \(money(expense - budget))"
                         : "还剩 \(money(budget - expense))"
                           + " · 用了 \(Int(ratio * 100))%")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(over ? .red
                                              : YangTheme.accent)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(YangTheme.accent.opacity(0.14))
                        Capsule()
                            .fill(over
                                  ? AnyShapeStyle(Color.red)
                                  : AnyShapeStyle(LinearGradient(
                                      colors: [YangTheme.sky,
                                               YangTheme.mintStrong],
                                      startPoint: .leading,
                                      endPoint: .trailing)))
                            .frame(width: max(
                                6, geo.size.width
                                    * min(ratio, 1)))
                    }
                }
                .frame(height: 8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "本月预算 \(money(budget))，"
            + (over ? "已超 \(money(expense - budget))"
                    : "还剩 \(money(budget - expense))")
            + "，点按修改")
    }

    private func stat(_ label: String, _ value: Double,
                      _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption)
                .foregroundStyle(YangTheme.secondary)
            Text(money(value))
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Personalized daily line: reads today's numbers,
    /// not a generic slogan rotation.
    private var quoteText: String {
        let todayOut = sum(todayEntries, "expense")
        let todayIn = sum(todayEntries, "income")
        let day = Calendar.current.component(.day, from: Date())
        if todayIn > 0, todayOut == 0 {
            return "今天只进不出，钱在替你上班。"
        }
        if todayOut == 0 {
            return ["今天还没花钱，钱包很安静。",
                    "不花钱的日子，也是一种收入。",
                    "记一笔，或者享受零支出的今天。"][day % 3]
        }
        if expense > 0, income > 0, expense > income {
            return "本月支出已超过收入，下一笔先想三秒。"
        }
        if todayOut >= 200 {
            return "今天花得不少，明天对钱包温柔一点。"
        }
        return ["每一笔都记下来，月底不猜账。",
                "小钱记清楚，大钱才留得住。",
                "花得明白，比花得少更重要。"][day % 3]
    }

    private var quoteSubText: String {
        let days = Set(monthEntries.map {
            Calendar.current.startOfDay(for: $0.date)
        }).count
        return "本月已记 \(days) 天 · 共 \(monthEntries.count) 笔"
    }

    private var quoteCard: some View {
        HStack(spacing: 12) {
            YangMark(size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(quoteText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YangTheme.text)
                Text(quoteSubText)
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .glassCard(radius: YangLayout.radiusCard)
    }

    private var insightCard: some View {
        let days = max(Calendar.current.component(
            .day, from: Date()), 1)
        let daily = expense / Double(days)
        let biggest = monthEntries
            .filter { $0.type != "income" }
            .max { $0.amount < $1.amount }
        return HStack(spacing: 12) {
            insight("日均支出", money(daily))
            insight("最大一笔", biggest.map {
                money($0.amount) } ?? "—")
            insight("结余率", income > 0
                ? "\(Int((income - expense) / income * 100))%"
                : "—")
        }
    }

    private func insight(_ title: String,
                         _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption)
                .foregroundStyle(YangTheme.secondary)
            Text(value)
                .font(.headline.weight(.semibold))
                .foregroundStyle(YangTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassCard(radius: YangLayout.radiusCard)
    }

    /// Last 7 days of spending as glass bars.
    private var weekBars: some View {
        let cal = Calendar.current
        let days: [(String, Double)] = (0..<7).reversed()
            .map { offset in
                let date = cal.date(
                    byAdding: .day, value: -offset,
                    to: Date()) ?? Date()
                let total = store.data.entries
                    .filter { $0.type != "income"
                        && cal.isDate($0.date,
                                      inSameDayAs: date) }
                    .reduce(0) { $0 + $1.amount }
                let label = offset == 0 ? "今"
                    : "\(cal.component(.day, from: date))"
                return (label, total)
            }
        let peak = max(days.map(\.1).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text("近 7 天支出").font(.headline)
                .foregroundStyle(YangTheme.text)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(days.enumerated()),
                        id: \.offset) { _, day in
                    VStack(spacing: 6) {
                        Text(day.1 > 0
                             ? "\(Int(day.1))" : "")
                            .font(.caption2)
                            .foregroundStyle(
                                YangTheme.secondary)
                            .lineLimit(1)
                        RoundedRectangle(cornerRadius: 6,
                                         style: .continuous)
                            .fill(LinearGradient(
                                colors: [YangTheme.sky,
                                         YangTheme.mint],
                                startPoint: .top,
                                endPoint: .bottom))
                            .frame(height: max(
                                6, 64 * day.1 / peak))
                        Text(day.0)
                            .font(.caption2)
                            .foregroundStyle(
                                YangTheme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .animation(YangMotion.spring, value: peak)
        }
        .padding(16)
        .glassCard(radius: YangLayout.radiusCard)
    }

    @ViewBuilder private var categoryBars: some View {
        let grouped = Dictionary(grouping: monthEntries.filter {
            $0.type != "income"
        }, by: \.category)
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.amount }) }
            .sorted { $0.1 > $1.1 }
        if !grouped.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("支出分类").font(.headline)
                ForEach(grouped, id: \.0) { name, value in
                    HStack(spacing: 10) {
                        Text(name).frame(width: 52, alignment: .leading)
                        GeometryReader { geo in
                            Capsule().fill(YangTheme.accent.opacity(0.55))
                                .frame(width: max(6, geo.size.width
                                    * value / max(expense, 1)))
                        }
                        .frame(height: 8)
                        Text(money(value))
                            .font(.subheadline)
                            .foregroundStyle(YangTheme.secondary)
                    }
                    .font(.subheadline)
                }
            }
            .padding(18)
            .glassCard(radius: YangLayout.radiusCard)
        }
    }

    @ViewBuilder private var list: some View {
        if monthEntries.isEmpty {
            Text("这个月还没有记录，点下面记一笔")
                .foregroundStyle(YangTheme.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
        } else {
            let groups = Dictionary(grouping: monthEntries) {
                Calendar.current.startOfDay(for: $0.date)
            }.sorted { $0.key > $1.key }
            ForEach(groups, id: \.key) { day, entries in
                VStack(alignment: .leading, spacing: 0) {
                    Text(dayText(day))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(YangTheme.secondary)
                        .padding(.bottom, 6)
                    ForEach(entries) { entry in
                        HStack(spacing: 12) {
                            Text(entry.category)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(YangTheme.accent.opacity(0.14),
                                            in: Capsule())
                            Text(entry.note.isEmpty ? "—" : entry.note)
                                .foregroundStyle(YangTheme.secondary)
                                .lineLimit(1)
                            Spacer()
                            Text((entry.type == "income" ? "+" : "−")
                                 + money(entry.amount))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(entry.type == "income"
                                                 ? YangTheme.accent
                                                 : YangTheme.text)
                        }
                        .padding(.vertical, 9)
                        .contextMenu {
                            Button(role: .destructive) {
                                Task { await store.delete(entry) }
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                        if entry.id != entries.last?.id {
                            YangRowDivider()
                        }
                    }
                }
                .padding(16)
                .glassCard(radius: YangLayout.radiusCard)
            }
        }
    }

    private var shortcutHelp: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("快捷指令").font(.headline)
            Text("打开「快捷指令」App，新建指令，添加动作时搜 YANG，选「记支出」或「记收入」，填金额/分类/备注即可；也可以用打开 URL：\(YangFlavor.current.scheme)://accounting/add?type=expense&amount=35&category=餐饮&note=午饭")
                .font(.footnote)
                .foregroundStyle(YangTheme.secondary)
        }
        .padding(16)
        .glassCard(radius: YangLayout.radiusCard)
    }

    /// Floating glass capsule: 记 / 收 with a springy
    /// press morph, hovering over the list.
    private var addButton: some View {
        YangGlassContainer(spacing: 12) {
            HStack(spacing: 0) {
                capsuleHalf("记", symbol: "minus",
                            prominent: true) {
                    addType = "expense"
                    showAdd = true
                }
                capsuleHalf("收", symbol: "plus",
                            prominent: false) {
                    addType = "income"
                    showAdd = true
                }
            }
            .padding(5)
            .glassCard(radius: 32)
            .shadow(color: YangTheme.sky.opacity(0.25),
                    radius: 18, y: 8)
        }
        .padding(.horizontal, 44)
        .padding(.bottom, 22)
    }

    private func capsuleHalf(
        _ title: String, symbol: String,
        prominent: Bool,
        action: @escaping () -> Void) -> some View {
        Button {
            YangAPI.haptic()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 13,
                                  weight: .bold))
                Text(title).font(.headline)
            }
            .foregroundStyle(prominent
                             ? YangTheme.onAccent
                             : YangTheme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background {
                if prominent {
                    Capsule(style: .continuous)
                        .fill(LinearGradient(
                            colors: [YangTheme.sky,
                                     YangTheme.mintStrong],
                            startPoint: .leading,
                            endPoint: .trailing))
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(PressSpringStyle())
        .accessibilityLabel(prominent ? "记支出" : "记收入")
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"; return f
    }()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"; return f
    }()

    private var monthText: String {
        Self.monthFormatter.string(from: month)
    }
    private func dayText(_ day: Date) -> String {
        Self.dayFormatter.string(from: day)
    }
    private func shiftMonth(_ delta: Int) {
        month = Calendar.current.date(byAdding: .month, value: delta,
                                      to: month) ?? month
    }
    private func money(_ value: Double) -> String {
        "¥" + String(format: value.truncatingRemainder(dividingBy: 1) == 0
                     ? "%.0f" : "%.2f", value)
    }
}

// MARK: - Quick add (big keypad)

struct QuickAddView: View {
    @ObservedObject var store: LedgerStore
    var initialType = "expense"
    var onDone: () -> Void
    @State private var type = "expense"
    @State private var amountText = ""
    @State private var category = ""
    @State private var note = ""

    private var categories: [String] {
        type == "income" ? store.data.incomeCategories
                         : store.data.expenseCategories
    }

    var body: some View {
        VStack(spacing: 16) {
            Picker("", selection: $type) {
                Text("支出").tag("expense")
                Text("收入").tag("income")
            }
            .pickerStyle(.segmented)
            .onChange(of: type) { _ in category = categories.first ?? "" }

            Text(amountText.isEmpty ? "¥0" : "¥" + amountText)
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72),
                                         spacing: 8)], spacing: 8) {
                ForEach(categories, id: \.self) { name in
                    Button(name) { category = name }
                        .font(.subheadline.weight(.medium))
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity)
                        .background(category == name
                                    ? YangTheme.accent.opacity(0.35)
                                    : YangTheme.cardFill,
                                    in: Capsule())
                        .foregroundStyle(YangTheme.text)
                }
            }

            TextField("备注（可选）", text: $note)
                .textFieldStyle(.roundedBorder)

            keypad

            Button {
                guard let amount = Double(amountText), amount > 0
                else { return }
                Task {
                    await store.add(
                        type: type, amount: amount,
                        category: category.isEmpty
                            ? (categories.first ?? "其他") : category,
                        note: note)
                    onDone()
                }
            } label: {
                Text("保存")
                    .font(.headline).foregroundStyle(YangTheme.onAccent)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(Double(amountText) ?? 0 > 0
                                ? YangTheme.accent : YangTheme.secondary.opacity(0.4),
                                in: Capsule())
            }
            .disabled(!(Double(amountText) ?? 0 > 0))
        }
        .padding(20)
        .onAppear { type = initialType; category = categories.first ?? "" }
        .presentationDetents([.large])
    }

    private var keypad: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9",
                    ".", "0", "⌫"]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(),
                                                            spacing: 8),
                                        count: 3), spacing: 8) {
            ForEach(keys, id: \.self) { key in
                Button { tap(key) } label: {
                    Text(key)
                        .font(.system(size: 26, weight: .medium,
                                      design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(YangTheme.cardFill,
                                    in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(YangTheme.text)
                }
            }
        }
    }

    private func tap(_ key: String) {
        switch key {
        case "⌫" :
            if !amountText.isEmpty { amountText.removeLast() }
        case "." :
            if !amountText.contains(".") {
                amountText += amountText.isEmpty ? "0." : "."
            }
        default:
            if let dot = amountText.firstIndex(of: "."),
               amountText.distance(from: dot, to: amountText.endIndex) > 2 {
                return
            }
            if amountText == "0" { amountText = key }
            else if amountText.count < 10 { amountText += key }
        }
    }
}

// MARK: - Categories

struct CategoryManageView: View {
    @ObservedObject var store: LedgerStore
    var onDone: () -> Void
    @State private var expense: [String] = []
    @State private var income: [String] = []
    @State private var newExpense = ""
    @State private var newIncome = ""
    /// 与记账主页同一个键；改完主页进度立刻变。
    @AppStorage("yang-accounting-budget")
    private var budget: Double = 0
    @State private var budgetText = ""
    @State private var budgetHint: String?
    @State private var exportURL: URL?
    @State private var exportError: String?

    var body: some View {
        NavigationStack {
            List {
                Section("月预算") {
                    HStack {
                        Text("¥").foregroundStyle(
                            YangTheme.secondary)
                        TextField("每月最多花多少",
                                  text: $budgetText)
                            .keyboardType(.decimalPad)
                        Button("保存") { saveBudget() }
                            .disabled(budgetText
                                .trimmingCharacters(
                                    in: .whitespaces).isEmpty)
                    }
                    if budget > 0 {
                        HStack {
                            Text("当前预算 ¥"
                                 + Self.amountText(budget)
                                 + " / 月")
                                .foregroundStyle(
                                    YangTheme.secondary)
                            Spacer()
                            Button("清除预算",
                                   role: .destructive) {
                                budget = 0
                                budgetText = ""
                                budgetHint = "已清除，主页"
                                    + "不再显示预算进度"
                            }
                        }
                    }
                    if let budgetHint {
                        Text(budgetHint)
                            .font(.caption)
                            .foregroundStyle(
                                YangTheme.secondary)
                    }
                }
                Section("导出") {
                    Button {
                        exportCSV()
                    } label: {
                        Label("导出全部流水（CSV）",
                              systemImage:
                                "square.and.arrow.up")
                    }
                    .disabled(store.data.entries.isEmpty)
                    Text(store.data.entries.isEmpty
                         ? "还没有流水，记一笔后再导出"
                         : "共 \(store.data.entries.count) 笔"
                           + "，含日期/类型/分类/金额/备注")
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                    if let exportError {
                        Text(exportError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                Section("支出分类") {
                    ForEach(expense, id: \.self) { Text($0) }
                        .onDelete { expense.remove(atOffsets: $0) }
                    HStack {
                        TextField("新分类", text: $newExpense)
                        Button("添加") {
                            add(&newExpense, to: &expense)
                        }
                    }
                }
                Section("收入分类") {
                    ForEach(income, id: \.self) { Text($0) }
                        .onDelete { income.remove(atOffsets: $0) }
                    HStack {
                        TextField("新分类", text: $newIncome)
                        Button("添加") { add(&newIncome, to: &income) }
                    }
                }
            }
            .navigationTitle("分类 · 预算 · 导出")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        Task {
                            await store.saveCategories(expense: expense,
                                                       income: income)
                            onDone()
                        }
                    }
                }
            }
            .onAppear {
                expense = store.data.expenseCategories
                income = store.data.incomeCategories
                if budget > 0 {
                    budgetText = Self.amountText(budget)
                }
            }
            .sheet(item: Binding(
                get: { exportURL.map { ExportItem(url: $0) } },
                set: { exportURL = $0?.url })) { item in
                ShareSheet(items: [item.url])
                    .yangThemeScheme()
            }
        }
    }

    private struct ExportItem: Identifiable {
        var url: URL
        var id: String { url.absoluteString }
    }

    private func saveBudget() {
        let text = budgetText.trimmingCharacters(
            in: .whitespaces)
        guard let value = Double(text), value > 0 else {
            budgetHint = "请输入大于 0 的金额，比如 3000"
            return
        }
        budget = value
        budgetText = Self.amountText(value)
        budgetHint = "已保存，主页本月区会显示进度"
        YangAPI.haptic()
    }

    /// 全部流水 → CSV 临时文件 → 系统分享。BOM 让
    /// Excel 直接认中文；字段带逗号/引号/换行时加引号。
    private func exportCSV() {
        exportError = nil
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        func field(_ raw: String) -> String {
            if raw.contains(",") || raw.contains("\"")
                || raw.contains("\n") {
                return "\"" + raw.replacingOccurrences(
                    of: "\"", with: "\"\"") + "\""
            }
            return raw
        }
        var lines = ["日期,类型,分类,金额,备注"]
        for entry in store.data.entries
            .sorted(by: { $0.at < $1.at }) {
            lines.append([
                formatter.string(from: entry.date),
                entry.type == "income" ? "收入" : "支出",
                field(entry.category),
                Self.amountText(entry.amount),
                field(entry.note),
            ].joined(separator: ","))
        }
        let day = DateFormatter()
        day.dateFormat = "yyyyMMdd"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "YANG记账-" + day.string(from: Date())
                + ".csv")
        do {
            try ("\u{FEFF}" + lines.joined(separator: "\n"))
                .write(to: url, atomically: true,
                       encoding: .utf8)
            exportURL = url
            YangAPI.diag("accounting_export_csv",
                         "count=\(store.data.entries.count)")
        } catch {
            exportError = "导出失败："
                + YangAPI.friendly(error) + "，再试一次"
            YangAPI.diag("accounting_export_failed",
                         YangAPI.friendly(error))
        }
    }

    private static func amountText(_ value: Double) -> String {
        String(format: value.truncatingRemainder(
            dividingBy: 1) == 0 ? "%.0f" : "%.2f", value)
    }

    private func add(_ text: inout String, to list: inout [String]) {
        let name = text.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, !list.contains(name) { list.append(name) }
        text = ""
    }
}


/// Springy press: scale down + slight lift on release,
/// the floating capsule's signature motion.
struct PressSpringStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.32,
                               dampingFraction: 0.62),
                       value: configuration.isPressed)
    }
}
