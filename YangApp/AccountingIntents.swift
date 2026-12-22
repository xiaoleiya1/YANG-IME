import AppIntents
import Foundation

/// Shortcuts / Action Button / Siri actions. Everything except
/// the 打开… actions runs in the background without opening the
/// app and answers with a dialog (Shortcuts can also speak it).
/// Find them in the Shortcuts app by searching YANG; any one can
/// be bound to the Action Button （设置 → 操作按钮 → 快捷指令）.
///
/// Per-project split (F1): YangShortcuts registers phrases by
/// YangFlavor.current — accounting single only 记账， honor only
/// 库存/知识库/经营， notify only 通知开关， remote/cloud/admin
/// only their own, keyboard none, full everything. The intent
/// structs still compile into every flavor (one codebase), so
/// each perform() also guards its flavor: a cross-project
/// intent found via Shortcuts search answers 这个功能不在本
/// 软件内 instead of firing another project's API (YangNet
/// would block it anyway). Truly hiding the structs needs
/// per-target compile flags, which the build does not have.

// MARK: - Helpers

private func moneyText(_ value: Double) -> String {
"¥" + String(format: value.truncatingRemainder(dividingBy: 1) == 0
? "%.0f" : "%.2f", value)
}

private func encoded(_ text: String) -> String {
text.addingPercentEncoding(
withAllowedCharacters:.urlQueryAllowed) ?? text
}

/// Full app may run everything; a single only its own
/// project's intents.
private func flavorAllowed(_ flavors: [YangFlavor]) -> Bool {
YangFlavor.current.isFull
|| flavors.contains(YangFlavor.current)
}

private let crossProjectDialog =
"这个功能不在本软件内，请打开对应的 YANG 软件"

// MARK: - 记账

struct RecordExpenseIntent: AppIntent {
static var title: LocalizedStringResource = "记支出"
static var description = IntentDescription(
"后台快速记一笔支出，不打开软件")
static var openAppWhenRun = false

@Parameter(title: "金额") var amount: Double
@Parameter(title: "分类", default: "餐饮") var category: String
@Parameter(title: "备注", default: "") var note: String

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.accounting]) else { return.result(dialog: "\(crossProjectDialog)") }
let ok = await LedgerStore.shared.add(
type: "expense", amount: amount, category: category,
note: note)
return.result(dialog: ok
? "已记支出 \(moneyText(amount))（\(category)）"
: "记账失败")
}
}

struct RecordIncomeIntent: AppIntent {
static var title: LocalizedStringResource = "记收入"
static var description = IntentDescription(
"后台快速记一笔收入，不打开软件")
static var openAppWhenRun = false

@Parameter(title: "金额") var amount: Double
@Parameter(title: "分类", default: "工资") var category: String
@Parameter(title: "备注", default: "") var note: String

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.accounting]) else { return.result(dialog: "\(crossProjectDialog)") }
let ok = await LedgerStore.shared.add(
type: "income", amount: amount, category: category,
note: note)
return.result(dialog: ok
? "已记收入 \(moneyText(amount))（\(category)）"
: "记账失败")
}
}

struct MonthSummaryIntent: AppIntent {
static var title: LocalizedStringResource = "本月收支"
static var description = IntentDescription(
"后台查看本月收入、支出和结余")
static var openAppWhenRun = false

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.accounting]) else { return.result(dialog: "\(crossProjectDialog)") }
let store = LedgerStore.shared
await store.refresh()
let cal = Calendar.current
let entries = await MainActor.run { store.data.entries}
let month = entries.filter {
cal.isDate($0.date, equalTo: Date(), toGranularity:.month)
}
let income = month.filter { $0.type == "income"}
.reduce(0) { $0 + $1.amount}
let expense = month.filter { $0.type != "income"}
.reduce(0) { $0 + $1.amount}
return.result(dialog:
"本月收入 \(moneyText(income))，支出 \(moneyText(expense))，结余 \(moneyText(income - expense))")
}
}

// MARK: - 通知开关（后台直接执行）

struct ToggleNotificationsIntent: AppIntent {
static var title: LocalizedStringResource = "切换通知开关"
static var description = IntentDescription(
"一键开启/关闭 YANG 通知接收，不打开软件")
static var openAppWhenRun = false

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.notify]) else { return.result(dialog: "\(crossProjectDialog)") }
let result = try await YangAPI.json(
"/api/notifications/toggle", method: "POST",
authorized: true)
let on = result["notifications"] as? Bool ?? true
return.result(dialog: on ? "通知已开启" : "通知已关闭")
}
}

struct SetNotificationsIntent: AppIntent {
static var title: LocalizedStringResource = "设置通知开关"
static var description = IntentDescription(
"明确开启或关闭 YANG 通知接收，不打开软件")
static var openAppWhenRun = false

@Parameter(title: "开启", default: true) var on: Bool

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.notify]) else { return.result(dialog: "\(crossProjectDialog)") }
_ = try await YangAPI.json(
"/api/settings", method: "POST",
body: ["notifications" : on], authorized: true)
return.result(dialog: on ? "通知已开启" : "通知已关闭")
}
}

// MARK: - 荣耀查询

struct QueryInventoryIntent: AppIntent {
static var title: LocalizedStringResource = "查库存"
static var description = IntentDescription(
"按机型关键词查门店库存台数和售价，不打开软件")
static var openAppWhenRun = false

@Parameter(title: "机型关键词", default: "") var keyword: String

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.honor]) else { return.result(dialog: "\(crossProjectDialog)") }
let store = try await YangAPI.json("/api/honor/store",
authorized: true)
let inventory = store["inventory"] as? [[String: Any]] ?? []
let key = keyword.trimmingCharacters(in:.whitespaces)
.lowercased()
let hits = inventory.filter {
key.isEmpty
|| (($0["model"] as? String ?? "")
+ ($0["variant"] as? String ?? ""))
.lowercased().contains(key)
}
if inventory.isEmpty {
return.result(dialog: "库存还没有数据，先在荣耀工作台录入")
}
if hits.isEmpty {
return.result(dialog: "没找到「\(keyword)」的库存")
}
let totalQty = hits.reduce(0) {
$0 + (($1["qty"] as? NSNumber)?.intValue ?? 0)
}
let lines = hits.prefix(6).map { item -> String in
let model = item["model"] as? String ?? ""
let variant = item["variant"] as? String ?? ""
let qty = (item["qty"] as? NSNumber)?.intValue ?? 0
let price = (item["price"] as? NSNumber)?.doubleValue ?? 0
return "\(model) \(variant) \(qty)台"
+ (price > 0 ? " \(moneyText(price))" : "")
}
let text = "共 \(totalQty) 台：\n" + lines.joined(separator: "\n")
return.result(dialog: "\(text)")
}
}

struct QueryKnowledgeIntent: AppIntent {
static var title: LocalizedStringResource = "查知识库"
static var description = IntentDescription(
"按关键词查荣耀知识库，返回条目摘要，不打开软件")
static var openAppWhenRun = false

@Parameter(title: "关键词") var keyword: String

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.honor]) else { return.result(dialog: "\(crossProjectDialog)") }
let result = try await YangAPI.json(
"/api/honor/search?q=\(encoded(keyword))&limit=5",
authorized: true)
let items = result["items"] as? [[String: Any]] ?? []
if items.isEmpty {
return.result(dialog: "知识库里没找到「\(keyword)」")
}
let lines = items.map { item -> String in
let title = item["title"] as? String ?? ""
let excerpt = item["excerpt"] as? String ?? ""
return title.isEmpty ? excerpt : "\(title)：\(excerpt)"
}
let text = lines.joined(separator: "\n")
return.result(dialog: "\(text)")
}
}

struct TodaySalesIntent: AppIntent {
static var title: LocalizedStringResource = "今日经营"
static var description = IntentDescription(
"查看今日门店销售台数和金额，不打开软件")
static var openAppWhenRun = false

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.honor]) else { return.result(dialog: "\(crossProjectDialog)") }
let store = try await YangAPI.json("/api/honor/store",
authorized: true)
let operations = store["operations"] as? [[String: Any]] ?? []
let f = DateFormatter()
f.dateFormat = "yyyy-MM-dd"
let today = f.string(from: Date())
let hits = operations.filter {
($0["date"] as? String ?? "").hasPrefix(today)
}
if hits.isEmpty {
return.result(dialog: "今日还没有经营记录")
}
let qty = hits.reduce(0) {
$0 + (($1["sales_qty"] as? NSNumber)?.intValue ?? 0)
}
let amount = hits.reduce(0.0) {
$0 + (($1["sales_amount"] as? NSNumber)?.doubleValue ?? 0)
}
return.result(dialog:
"今日销售 \(qty) 台，\(moneyText(amount))")
}
}

struct ServerStatusIntent: AppIntent {
static var title: LocalizedStringResource = "服务器状态"
static var description = IntentDescription(
"查看服务器在线、CPU、内存、磁盘，不打开软件")
static var openAppWhenRun = false

func perform() async throws -> some IntentResult & ProvidesDialog {
guard flavorAllowed([.admin]) else { return.result(dialog: "\(crossProjectDialog)") }
// Capsule is a full-app aggregate; the admin single reads
// it through its own read-only probe namespace instead
// (legacy /api/capsule is cross-project-blocked there).
let capsule = try await YangAPI.json(
YangFlavor.current.isFull
? "/api/capsule" : "/api/admin/probe/capsule",
authorized: true)
let server = capsule["server"] as? [String: Any] ?? [:]
let online = server["online"] as? Bool ?? false
guard online else { return.result(dialog: "服务器离线")}
let cpu = (server["cpu_percent"] as? NSNumber)?.intValue ?? 0
let mem = (server["memory_used_percent"] as? NSNumber)?
.intValue ?? 0
let disk = (server["disk_used_percent"] as? NSNumber)?
.intValue ?? 0
return.result(dialog:
"服务器在线，CPU \(cpu)% · 内存 \(mem)% · 磁盘 \(disk)%")
}
}

// MARK: - 打开页面

private func openPage(_ host: String) {
PendingDeepLink.open(YangFlavor.current.url(host))
}

struct OpenHonorIntent: AppIntent {
static var title: LocalizedStringResource = "打开荣耀工作台"
static var openAppWhenRun = true
func perform() async throws -> some IntentResult {
guard flavorAllowed([.honor]) else { return.result() }
openPage("honor")
return.result()
}
}

struct OpenAccountingIntent: AppIntent {
static var title: LocalizedStringResource = "打开记账"
static var openAppWhenRun = true
func perform() async throws -> some IntentResult {
guard flavorAllowed([.accounting]) else { return.result() }
openPage("accounting")
return.result()
}
}

struct OpenRemoteIntent: AppIntent {
static var title: LocalizedStringResource = "打开远程控制"
static var openAppWhenRun = true
func perform() async throws -> some IntentResult {
guard flavorAllowed([.remote]) else { return.result() }
openPage("remote")
return.result()
}
}

struct OpenDriveIntent: AppIntent {
static var title: LocalizedStringResource = "打开网盘"
static var openAppWhenRun = true
func perform() async throws -> some IntentResult {
guard flavorAllowed([.cloud]) else { return.result() }
openPage("drive")
return.result()
}
}

struct OpenNotificationsIntent: AppIntent {
    static var title: LocalizedStringResource = "打开通知记录"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        guard flavorAllowed([.notify])
        else { return .result() }
        openPage("notifications")
        return .result()
    }
}

// MARK: - Siri / 操作按钮推荐短语

struct YangShortcuts: AppShortcutsProvider {
static var appShortcuts: [AppShortcut] {
switch YangFlavor.current {
case .accounting:
return [
AppShortcut(intent: RecordExpenseIntent(),
phrases: ["用 \(.applicationName) 记支出",
"在 \(.applicationName) 记一笔支出"],
shortTitle: "记支出",
systemImageName: "minus.circle"),
AppShortcut(intent: RecordIncomeIntent(),
phrases: ["用 \(.applicationName) 记收入",
"在 \(.applicationName) 记一笔收入"],
shortTitle: "记收入",
systemImageName: "plus.circle"),
AppShortcut(intent: MonthSummaryIntent(),
phrases: ["用 \(.applicationName) 看本月收支"],
shortTitle: "本月收支",
systemImageName: "yensign.circle"),
AppShortcut(intent: OpenAccountingIntent(),
phrases: ["用 \(.applicationName) 打开记账"],
shortTitle: "打开记账",
systemImageName: "yensign.circle"),
]
case .honor:
return [
AppShortcut(intent: QueryInventoryIntent(),
phrases: ["用 \(.applicationName) 查库存",
"\(.applicationName) 查库存"],
shortTitle: "查库存",
systemImageName: "shippingbox"),
AppShortcut(intent: QueryKnowledgeIntent(),
phrases: ["用 \(.applicationName) 查知识库"],
shortTitle: "查知识库",
systemImageName: "book"),
AppShortcut(intent: TodaySalesIntent(),
phrases: ["用 \(.applicationName) 看今日经营"],
shortTitle: "今日经营",
systemImageName: "chart.bar"),
AppShortcut(intent: OpenHonorIntent(),
phrases: ["用 \(.applicationName) 打开荣耀工作台"],
shortTitle: "打开荣耀工作台",
systemImageName: "storefront"),
]
case .remote:
return [
AppShortcut(intent: OpenRemoteIntent(),
phrases: ["用 \(.applicationName) 打开远程控制"],
shortTitle: "打开远程控制",
systemImageName: "display"),
]
case .cloud:
return [
AppShortcut(intent: OpenDriveIntent(),
phrases: ["用 \(.applicationName) 打开云空间"],
shortTitle: "打开云空间",
systemImageName: "icloud"),
]
case .notify:
return [
AppShortcut(intent: ToggleNotificationsIntent(),
phrases: ["用 \(.applicationName) 切换通知",
"\(.applicationName) 通知开关"],
shortTitle: "切换通知开关",
systemImageName: "bell"),
AppShortcut(intent: SetNotificationsIntent(),
phrases: ["用 \(.applicationName) 设置通知开关"],
shortTitle: "设置通知开关",
systemImageName: "bell"),
AppShortcut(intent: OpenNotificationsIntent(),
phrases: ["用 \(.applicationName) 打开通知记录"],
shortTitle: "打开通知记录",
systemImageName: "bell.badge"),
]
case .admin:
return [
AppShortcut(intent: ServerStatusIntent(),
phrases: ["用 \(.applicationName) 看服务器状态"],
shortTitle: "服务器状态",
systemImageName: "server.rack"),
]
case .keyboard:
return []
case .full:
return [
AppShortcut(intent: RecordExpenseIntent(),
phrases: ["用 \(.applicationName) 记支出",
"在 \(.applicationName) 记一笔支出"],
shortTitle: "记支出",
systemImageName: "minus.circle"),
AppShortcut(intent: RecordIncomeIntent(),
phrases: ["用 \(.applicationName) 记收入",
"在 \(.applicationName) 记一笔收入"],
shortTitle: "记收入",
systemImageName: "plus.circle"),
AppShortcut(intent: ToggleNotificationsIntent(),
phrases: ["用 \(.applicationName) 切换通知",
"\(.applicationName) 通知开关"],
shortTitle: "切换通知开关",
systemImageName: "bell"),
AppShortcut(intent: QueryInventoryIntent(),
phrases: ["用 \(.applicationName) 查库存",
"\(.applicationName) 查库存"],
shortTitle: "查库存",
systemImageName: "shippingbox"),
AppShortcut(intent: QueryKnowledgeIntent(),
phrases: ["用 \(.applicationName) 查知识库"],
shortTitle: "查知识库",
systemImageName: "book"),
AppShortcut(intent: TodaySalesIntent(),
phrases: ["用 \(.applicationName) 看今日经营"],
shortTitle: "今日经营",
systemImageName: "chart.bar"),
AppShortcut(intent: ServerStatusIntent(),
phrases: ["用 \(.applicationName) 看服务器状态"],
shortTitle: "服务器状态",
systemImageName: "server.rack"),
AppShortcut(intent: MonthSummaryIntent(),
phrases: ["用 \(.applicationName) 看本月收支"],
shortTitle: "本月收支",
systemImageName: "yensign.circle"),
AppShortcut(intent: SetNotificationsIntent(),
phrases: ["用 \(.applicationName) 设置通知开关"],
shortTitle: "设置通知开关",
systemImageName: "bell"),
AppShortcut(intent: OpenAccountingIntent(),
phrases: ["用 \(.applicationName) 打开记账"],
shortTitle: "打开记账",
systemImageName: "yensign.circle"),
AppShortcut(intent: OpenHonorIntent(),
phrases: ["用 \(.applicationName) 打开荣耀工作台"],
shortTitle: "打开荣耀工作台",
systemImageName: "storefront"),
AppShortcut(intent: OpenRemoteIntent(),
phrases: ["用 \(.applicationName) 打开远程控制"],
shortTitle: "打开远程控制",
systemImageName: "display"),
AppShortcut(intent: OpenDriveIntent(),
phrases: ["用 \(.applicationName) 打开云空间"],
shortTitle: "打开云空间",
systemImageName: "icloud"),
AppShortcut(intent: OpenNotificationsIntent(),
phrases: ["用 \(.applicationName) 打开通知记录"],
shortTitle: "打开通知记录",
systemImageName: "bell.badge"),
]
}
}
}
