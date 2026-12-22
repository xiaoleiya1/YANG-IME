import SwiftUI
import UIKit

/// Native admin （后台）: hard settings only, grouped and folded.
/// Each group is one compact header row (icon + title + summary
/// + chevron); tapping expands it in place, so future setting
/// groups append as one more header instead of a long vertical
/// wall of expanded rows (2026-12-17 user direction).
/// 安全 group holds exactly three things: 面容登录开关，
/// 面容匹配状态，后台密码修改. 推送 group: full keeps
/// Bark / YANG channel choice (default Bark) + per-source
/// switches; the admin single keeps only the per-source
/// hard switches （推送规则）, written via /api/admin/
/// settings — channel choice is a daily setting owned by
/// the notify single / full, and the legacy /api/
/// notifications/* calls are cross-project for admin.
/// 首页设置 group (second level only, never a
/// first-level entry): home card show/order, nav tiles
/// per row, nav show/order, custom nav pages with 介绍.
/// 锁屏密码
/// lives in 安卓远程控制
/// (popup-guided when needed), server status on home.
struct AdminView: View {
    @ObservedObject var store: HomeStore
    /// Full app passes onBack; the admin single is a root
    /// page: no back, gear opens its own settings
    /// (version / diagnostics only). 首页设置 / 推送控制 /
    /// API 介绍 below are the admin job itself and stay.
    var onBack: (() -> Void)? = nil
    var onOpenSettings: () -> Void = {}

    @StateObject private var toast = ToastCenter()
    @State private var unlocked = false
    @State private var expanded: Set<String> = ["security"]
    @State private var faceLogin = YangAPI.faceLoginEnabled
    @State private var securityTick = 0
    @State private var showPasswordSheet = false
    /// nil = closed; .add / .edit(custom) for the nav sheet.
    @State private var navSheet: NavSheetKind?
    @State private var apiResults: [String: String] = [:]
    @State private var apiChecking = false
    /// Admin-single push rules, read/written only through
    /// /api/admin/settings (server lands push_rules in the
    /// notify project's settings file). Kept local instead
    /// of HomeStore: store.fetchSettings()/setPushRule()
    /// ride legacy /api/settings + /api/notifications/*
    /// paths, the latter cross-project-blocked for admin.
    @State private var adminPushRules:
        [String: HomeStore.PushRule] = [:]
    @State private var adminPushMode = "bark"
    @State private var adminPushLoaded = false

    private enum NavSheetKind: Identifiable {
        case add
        case edit(HomeStore.CustomTool)
        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let tool): return "edit-" + tool.path
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            NativePageHeader(title: "后台", onBack: onBack) {
                settingsButton
            }
            if !unlocked {
                AuthGateView(title: "后台", requireFace: true) {
                    unlocked = true
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        securityGroup
                        pushGroup
                        homeGroup
                        apiGroup
                    }
                    .padding(.horizontal, YangLayout.margin)
                    .padding(.top, 2)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
            }
        }
        .toastOverlay(toast)
        .sheet(isPresented: $showPasswordSheet) {
            ChangePasswordSheet(toast: toast)
                .yangThemeScheme()
        }
        .sheet(item: $navSheet) { kind in
            switch kind {
            case .add:
                NavPageSheet(store: store, toast: toast,
                             editing: nil)
                    .yangThemeScheme()
            case .edit(let tool):
                NavPageSheet(store: store, toast: toast,
                             editing: tool)
                    .yangThemeScheme()
            }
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

    // MARK: - Foldable group chrome (extensible)

    /// One compact group: header row always visible, rows fold
    /// away. Add a future group by adding one call like
    /// `securityGroup` — no page restructure needed.
    private func group<Content: View>(
        id: String, icon: String, title: String, summary: String,
        @ViewBuilder content: () -> Content) -> some View {
        let open = expanded.contains(id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(YangMotion.spring) {
                    if open { expanded.remove(id) }
                    else { expanded.insert(id) }
                }
                YangAPI.haptic()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(YangTheme.accent)
                        .frame(width: 34, height: 34)
                        .glassCapsule(interactive: false)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(YangTheme.text)
                    Spacer(minLength: 8)
                    if !open {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                YangRowDivider()
                content()
            }
        }
        .yangGroupedCard()
        .animation(YangMotion.spring, value: open)
    }

    private func row<Content: View>(
        _ title: String,
        @ViewBuilder trailing: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title).foregroundStyle(YangTheme.text)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 11)
    }

    // MARK: - API 介绍 + 一键体检

    private struct APIItem: Identifiable {
        var path: String
        var name: String
        var purpose: String
        var id: String { path }
    }

    /// Full app: whole-system sweep, namespace paths
    /// (server resolves /api/<project>/* for the full
    /// token; update channels are shared, Bark and the
    /// drive service keep their own non-/api surfaces).
    private static let fullAPIItems: [APIItem] = [
        .init(path: "/api/full/health", name: "健康检查",
              purpose: "服务器接口是否活着"),
        .init(path: "/api/full/capsule", name: "首页状态",
              purpose: "服务器与网络状态汇总"),
        .init(path: "/api/full/settings", name: "系统设置",
              purpose: "通知方式、首页布局、推送规则"),
        .init(path: "/api/notify/history", name: "通知记录",
              purpose: "转发到 iPhone 的通知历史"),
        .init(path: "/api/honor/stats", name: "荣耀知识库",
              purpose: "知识库条目与分类统计"),
        .init(path: "/api/remote/shares", name: "远程分享",
              purpose: "远程观看分享链接列表"),
        .init(path: "/api/update/ios", name: "iOS 更新",
              purpose: "软件内更新通道版本"),
        .init(path: "/api/update/windows", name: "Windows 更新",
              purpose: "电脑客户端更新通道"),
        .init(path: "/bark/ping", name: "Bark 推送",
              purpose: "锁屏推送服务是否可用"),
        .init(path: "/tools/drive/api/list?parent=root",
              name: "云空间文件", purpose: "网盘文件列表"),
    ]

    /// Admin single: only its own namespace + shared
    /// surfaces. Probing capsule/push/android/honor/drive
    /// here only produced cross-project 403s dressed as
    /// 异常 (F1); those projects体检 in their own apps /
    /// the full app.
    private static var adminAPIItems: [APIItem] { [
        .init(path: "/api/admin/health", name: "健康检查",
              purpose: "后台接口是否活着"),
        .init(path: "/api/admin/whoami", name: "设备匹配",
              purpose: "当前配对身份是否有效"),
        .init(path: "/api/admin/settings", name: "硬设置",
              purpose: "首页布局、推送规则等后台设置"),
        .init(path: "/api/admin/devices", name: "配对设备",
              purpose: "已配对设备列表与状态"),
        .init(path: "/api/admin/rate-limit", name: "限流统计",
              purpose: "接口限流命中情况"),
        .init(path: "/api/admin/diag/summary",
              name: "诊断汇总", purpose: "客户端诊断事件汇总"),
        .init(path: "/api/admin/crash", name: "崩溃日志",
              purpose: "最近上报的崩溃记录"),
        .init(path: "/api/admin/automation/rules",
              name: "自动化规则", purpose: "后台自动化规则列表"),
        .init(path: YangFlavor.current.updatePath,
              name: "后台更新", purpose: "本软件更新通道版本"),
    ] }

    private var apiItems: [APIItem] {
        YangFlavor.current.isFull
            ? Self.fullAPIItems : Self.adminAPIItems
    }

    private var apiGroup: some View {
        group(id: "api", icon: "list.bullet.rectangle",
              title: "API 介绍",
              summary: apiResults.isEmpty
                  ? "\(apiItems.count) 个接口"
                  : "已体检") {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    Task { await checkAllAPIs() }
                } label: {
                    HStack(spacing: 8) {
                        if apiChecking {
                            ProgressView()
                        } else {
                            Image(systemName: "stethoscope")
                        }
                        Text(apiChecking ? "体检中…"
                             : YangFlavor.current.isFull
                                 ? "一键体检全部 API"
                                 : "一键体检后台 API")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if !apiResults.isEmpty {
                            Text(apiSummary)
                                .font(.caption)
                                .foregroundStyle(
                                    YangTheme.secondary)
                        }
                    }
                    .foregroundStyle(YangTheme.accent)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(apiChecking)
                ForEach(Array(apiItems.enumerated()),
                        id: \.element.id) { index, item in
                    YangRowDivider()
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(item.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(YangTheme.text)
                            Spacer(minLength: 8)
                            Text(apiResults[item.path] ?? "未测")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(
                                    apiResults[item.path]?
                                        .hasPrefix("正常") == true
                                        ? YangTheme.accent
                                        : YangTheme.secondary)
                                .monospacedDigit()
                        }
                        Text(item.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(YangTheme.secondary)
                            .lineLimit(1)
                        Text(item.purpose)
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                    }
                    .padding(.vertical, 9)
                }
            }
        }
    }

    private var apiSummary: String {
        let ok = apiResults.values
            .filter { $0.hasPrefix("正常") }.count
        return "\(ok)/\(apiItems.count) 正常"
    }

    /// GET-only health sweep: status + latency per API,
    /// nothing written. The list is flavor-scoped above,
    /// so no probe here is cross-project; raw session (not
    /// YangNet.data) because the sweep wants the status
    /// code itself instead of a thrown human error.
    private func checkAllAPIs() async {
        apiChecking = true
        apiResults = [:]
        await withTaskGroup(of: (String, String).self) { group in
            for item in apiItems {
                group.addTask {
                    let start = Date()
                    var request = YangAPI.request(
                        item.path, authorized: true)
                    request.timeoutInterval = 10
                    // Internal cross-project tag must never
                    // reach the server (YangNet.data strips
                    // it; this sweep bypasses data()).
                    request.setValue(nil, forHTTPHeaderField:
                        "X-Yang-Cross-Project")
                    do {
                        let (_, response) = try await YangNet
                            .session.data(for: request)
                        let ms = Int(Date()
                            .timeIntervalSince(start) * 1000)
                        let code = (response
                            as? HTTPURLResponse)?.statusCode ?? 0
                        return (item.path, code == 200
                                ? "正常 · \(ms)ms"
                                : "异常 \(code) · \(ms)ms")
                    } catch {
                        let ms = Int(Date()
                            .timeIntervalSince(start) * 1000)
                        return (item.path, "不通 · \(ms)ms")
                    }
                }
            }
            for await (path, result) in group {
                apiResults[path] = result
            }
        }
        apiChecking = false
        YangAPI.haptic()
    }

    // MARK: - 安全 (exactly three items)

    private var securityGroup: some View {
        let matched = YangAPI.faceMatched
        return group(
            id: "security", icon: "lock.shield", title: "安全",
            summary: (faceLogin ? "面容登录开" : "面容登录关")
                + " · " + (matched ? "已匹配" : "未匹配")) {
            VStack(spacing: 0) {
                row("开启面容登录") {
                    Toggle("", isOn: $faceLogin)
                        .labelsHidden()
                        .tint(YangTheme.accent)
                        .onChange(of: faceLogin) { on in
                            YangAPI.faceLoginEnabled = on
                            YangAPI.diag("face_login_toggle",
                                         on ? "on" : "off")
                            toast.show(on ? "面容登录已开启"
                                          : "面容登录已关闭，用后台密码进入")
                        }
                }
                YangRowDivider()
                row("当前设备面容") {
                    if matched {
                        Label("已匹配", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(YangTheme.accent)
                    } else {
                        Button("匹配") {
                            Task {
                                if await FaceAuth.authenticate(
                                    reason: "匹配当前面容") {
                                    YangAPI.faceMatched = true
                                    securityTick += 1
                                    toast.show("面容已匹配")
                                } else {
                                    toast.show("面容验证未通过")
                                }
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(YangTheme.accent)
                        .yangGlassButton()
                    }
                }
                YangRowDivider()
                Button { showPasswordSheet = true } label: {
                    HStack(spacing: 12) {
                        Text("后台密码")
                            .foregroundStyle(YangTheme.text)
                        Spacer(minLength: 8)
                        Text("修改")
                            .font(.subheadline)
                            .foregroundStyle(YangTheme.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YangTheme.secondary)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .id(securityTick)
        }
    }

    // MARK: - 推送控制

    private static let pushSources: [(String, String, String)] = [
        ("gmail", "邮箱", "envelope.fill"),
        ("drive", "网盘", "externaldrive.fill"),
        ("album", "相册", "photo.on.rectangle.angled"),
        ("honor", "荣耀", "storefront.fill"),
        ("accounting", "记账", "yensign.circle.fill"),
        ("system", "系统", "gearshape.fill"),
        ("server", "服务器", "server.rack"),
        ("first", "First 消息", "sparkles"),
        ("pair", "设备配对", "link"),
    ]

    /// Full: channel choice + per-source switches via
    /// HomeStore (legacy paths, full token). Admin single:
    /// per-source hard switches only — no channel picker
    /// （通知方式 is the notify project's daily setting），
    /// read/written via /api/admin/settings because
    /// store.setNotificationsMode/setPushRule ride
    /// /api/notifications/*, which YangNet blocks as
    /// notify-owned for the admin flavor.
    @ViewBuilder
    private var pushGroup: some View {
        if YangFlavor.current.isFull {
            group(
                id: "push", icon: "bell.badge",
                title: "推送控制",
                summary: store.notificationsMode == "yang"
                    ? "YANG" : "Bark") {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Text("推送渠道")
                            .foregroundStyle(YangTheme.text)
                        Spacer()
                        Picker("推送渠道", selection: Binding(
                            get: { store.notificationsMode },
                            set: { store.setNotificationsMode($0) })) {
                            Text("Bark").tag("bark")
                            Text("YANG").tag("yang")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                        .accessibilityLabel("推送渠道")
                    }
                    .padding(.vertical, 11)
                    ForEach(Self.pushSources, id: \.0) {
                        source, label, symbol in
                        YangRowDivider()
                        pushSourceRow(
                            source: source, label: label,
                            symbol: symbol,
                            enabled: store.pushRules[source]?
                                .enabled != false) {
                            store.setPushRule(
                                source: source, enabled: $0)
                        }
                    }
                }
                .onAppear { store.fetchSettings() }
            }
        } else {
            let disabled = Self.pushSources.filter {
                adminPushRules[$0.0]?.enabled == false
            }.count
            group(
                id: "push", icon: "bell.badge",
                title: "推送规则",
                summary: !adminPushLoaded ? "按来源开关"
                    : disabled == 0 ? "全部开启"
                    : "\(disabled) 个来源已关") {
                VStack(spacing: 0) {
                    ForEach(Array(Self.pushSources.enumerated()),
                            id: \.element.0) {
                        index, item in
                        if index > 0 { YangRowDivider() }
                        pushSourceRow(
                            source: item.0, label: item.1,
                            symbol: item.2,
                            enabled: adminPushRules[item.0]?
                                .enabled != false) {
                            setAdminPushRule(
                                source: item.0, enabled: $0)
                        }
                    }
                }
                .onAppear {
                    Task { await loadAdminPushRules() }
                }
            }
        }
    }

    private func pushSourceRow(
        source: String, label: String, symbol: String,
        enabled: Bool,
        setEnabled: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(YangTheme.accent)
                .frame(width: 30, height: 30)
                .glassCapsule(interactive: false)
            Text(label)
                .foregroundStyle(enabled ? YangTheme.text
                                         : YangTheme.secondary)
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { enabled }, set: setEnabled))
                .labelsHidden()
                .tint(YangTheme.accent)
        }
        .padding(.vertical, 9)
    }

    /// Admin settings view includes the notify fields
    /// (notifications_mode + push_rules); the write side
    /// accepts push_rules and lands it in the notify
    /// project's settings file server-side.
    private func loadAdminPushRules() async {
        guard let result = try? await YangAPI.json(
            "/api/admin/settings", authorized: true)
        else { return }
        applyAdminPushSettings(result)
    }

    private func applyAdminPushSettings(
        _ result: [String: Any]) {
        if let mode = result["notifications_mode"]
            as? String,
           mode == "bark" || mode == "yang" {
            adminPushMode = mode
        }
        if let raw = result["push_rules"]
            as? [String: Any] {
            var rules: [String: HomeStore.PushRule] = [:]
            for (source, value) in raw {
                guard let rule = value as? [String: Any]
                else { continue }
                rules[source] = HomeStore.PushRule(
                    enabled: rule["enabled"] as? Bool,
                    channel: rule["channel"] as? String)
            }
            adminPushRules = rules
        }
        adminPushLoaded = true
    }

    private func setAdminPushRule(source: String,
                                  enabled: Bool) {
        let previous = adminPushRules
        var next = adminPushRules
        // A rule follows the currently chosen channel;
        // pinning bark would override a YANG selection.
        next[source] = HomeStore.PushRule(
            enabled: enabled,
            channel: adminPushRules[source]?.channel
                ?? adminPushMode)
        adminPushRules = next
        YangAPI.haptic()
        Task {
            // Server replaces the whole push_rules table
            // on write, so send every known rule, not just
            // the toggled source.
            let payload: [String: [String: Any]] =
                next.mapValues {
                    ["enabled": $0.enabled != false,
                     "channel": $0.channel ?? adminPushMode]
                }
            let result = try? await YangAPI.json(
                "/api/admin/settings", method: "POST",
                body: ["push_rules": payload],
                authorized: true)
            let ignored = result?["ignored_fields"]
                as? [String] ?? []
            guard let result,
                  result["push_rules"] is [String: Any],
                  !ignored.contains("push_rules") else {
                adminPushRules = previous
                toast.show("推送规则保存失败")
                YangAPI.diag("admin_push_rule_failed", source)
                await loadAdminPushRules()
                return
            }
            applyAdminPushSettings(result)
        }
    }

    // MARK: - 首页设置 (second level only)

    private static let homeCards: [(String, String, String)] = [
        ("greeting", "时间天气", "clock.fill"),
        ("notifications", "通知", "bell.fill"),
        ("server", "服务器", "server.rack"),
    ]

    /// Built-in nav pages, same paths HomeView routes on.
    private static let builtinNav: [(String, String, String)] = [
        ("/tools/cloud/", "云空间", "icloud.fill"),
        ("/tools/remote/", "远程控制", "display"),
        ("/tools/honor/", "荣耀", "storefront.fill"),
        ("/tools/accounting/", "记账", "yensign.circle.fill"),
    ]

    private struct NavItem: Identifiable {
        var path: String
        var name: String
        var symbol: String
        var description: String?
        var custom: HomeStore.CustomTool?
        var id: String { path }
    }

    /// Full nav list in saved order, hidden included —
    /// this is the list 首页设置 reorders.
    private var navItems: [NavItem] {
        var items = Self.builtinNav.map {
            NavItem(path: $0.0, name: $0.1, symbol: $0.2,
                    description: nil, custom: nil)
        }
        items += store.customTools.map {
            NavItem(path: $0.path, name: $0.name,
                    symbol: "safari",
                    description: $0.description, custom: $0)
        }
        let order = store.toolsOrder
        return items.sorted {
            (order.firstIndex(of: $0.path) ?? 999)
                < (order.firstIndex(of: $1.path) ?? 999)
        }
    }

    private var homeGroup: some View {
        let shownCards = Self.homeCards.filter {
            store.cardEnabled($0.0) }.count
        return group(
            id: "home", icon: "house", title: "首页设置",
            summary: "\(shownCards) 张卡片 · 导航每行 "
                + "\(store.navColumns) 个") {
            VStack(spacing: 0) {
                sectionLabel("首页卡片")
                ForEach(Array(store.cardsOrder.enumerated()),
                        id: \.element) { index, key in
                    if let card = Self.homeCards.first(
                        where: { $0.0 == key }) {
                        if index > 0 { YangRowDivider() }
                        homeCardRow(card, index: index,
                                    shownCards: shownCards)
                    }
                }
                YangRowDivider()
                sectionLabel("导航页")
                HStack(spacing: 8) {
                    Text("每行数量")
                        .foregroundStyle(YangTheme.text)
                    Spacer()
                    Picker("每行数量", selection: Binding(
                        get: { store.navColumns },
                        set: { store.setNavColumns($0) })) {
                        Text("2 个").tag(2)
                        Text("3 个").tag(3)
                        Text("4 个").tag(4)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    .accessibilityLabel("导航每行数量")
                }
                .padding(.vertical, 11)
                ForEach(Array(navItems.enumerated()),
                        id: \.element.id) { index, item in
                    YangRowDivider()
                    navRow(item, index: index)
                }
                YangRowDivider()
                Button { navSheet = .add } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(YangTheme.accent)
                            .frame(width: 30, height: 30)
                            .glassCapsule(interactive: false)
                        Text("添加导航页")
                            .foregroundStyle(YangTheme.text)
                        Spacer(minLength: 8)
                        Text("名称 · 介绍 · 网址")
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .onAppear { store.fetchSettings() }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(YangTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
            .padding(.bottom, 2)
    }

    private func moveButtons(
        index: Int, count: Int,
        move: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 2) {
            moveButton("chevron.up", disabled: index == 0) {
                move(-1)
            }
            moveButton("chevron.down",
                       disabled: index >= count - 1) {
                move(1)
            }
        }
    }

    private func moveButton(
        _ symbol: String, disabled: Bool,
        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(disabled
                    ? YangTheme.secondary.opacity(0.35)
                    : YangTheme.accent)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func homeCardRow(
        _ card: (String, String, String), index: Int,
        shownCards: Int) -> some View {
        let enabled = store.cardEnabled(card.0)
        return HStack(spacing: 12) {
            Image(systemName: card.2)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(YangTheme.accent)
                .frame(width: 30, height: 30)
                .glassCapsule(interactive: false)
            Text(card.1)
                .foregroundStyle(enabled ? YangTheme.text
                                         : YangTheme.secondary)
            Spacer(minLength: 8)
            moveButtons(index: index,
                        count: store.cardsOrder.count) {
                store.moveCard(card.0, by: $0)
            }
            Toggle("", isOn: Binding(
                get: { enabled },
                set: { store.setCardEnabled(card.0, $0) }))
                .labelsHidden()
                .tint(YangTheme.accent)
                // Keep at least one card on home.
                .disabled(enabled && shownCards <= 1)
        }
        .padding(.vertical, 9)
    }

    private func navRow(_ item: NavItem,
                        index: Int) -> some View {
        let shown = !store.hiddenTools.contains(item.path)
        let paths = navItems.map(\.path)
        return HStack(spacing: 12) {
            Image(systemName: item.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(YangTheme.accent)
                .frame(width: 30, height: 30)
                .glassCapsule(interactive: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .foregroundStyle(shown ? YangTheme.text
                                           : YangTheme.secondary)
                    .lineLimit(1)
                if let description = item.description,
                   !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let custom = item.custom {
                Button { navSheet = .edit(custom) } label: {
                    Image(systemName: "pencil")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.accent)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑\(item.name)")
            }
            moveButtons(index: index, count: paths.count) {
                store.moveTool(item.path, in: paths, by: $0)
            }
            Toggle("", isOn: Binding(
                get: { shown },
                set: { store.setToolHidden(item.path, !$0) }))
                .labelsHidden()
                .tint(YangTheme.accent)
        }
        .padding(.vertical, 9)
    }
}

/// 添加/编辑自定义导航页：名称 + 介绍 + 网址，保存后
/// 出现在首页导航里，介绍显示在名称下面；点开在
/// 软件内浏览器打开，不跳 Safari。
private struct NavPageSheet: View {
    @ObservedObject var store: HomeStore
    var toast: ToastCenter
    var editing: HomeStore.CustomTool?

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var intro = ""
    @State private var address = ""
    @State private var confirmDelete = false

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && HomeView.customURL(address) != nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                field("名称", text: $name)
                field("介绍（显示在名称下面）", text: $intro)
                field("网址，如 example.com", text: $address,
                      keyboard: .URL)
                Button {
                    save()
                } label: {
                    Text(editing == nil ? "添加" : "保存")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .yangGlassButton(prominent: true)
                .disabled(!canSave)
                if editing != nil {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Text("删除这个导航页")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .yangGlassButton()
                }
                Spacer()
            }
            .padding(YangLayout.margin)
            .background(YangBackground())
            .navigationTitle(editing == nil
                             ? "添加导航页" : "编辑导航页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                if let editing {
                    name = editing.name
                    intro = editing.description ?? ""
                    address = editing.path
                }
            }
            .alert("删除这个导航页？",
                   isPresented: $confirmDelete) {
                Button("删除", role: .destructive) {
                    if let editing {
                        store.deleteCustomTool(editing.path)
                        toast.show("已删除\(editing.name)")
                    }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func field(_ title: String, text: Binding<String>,
                       keyboard: UIKeyboardType = .default)
        -> some View {
        TextField(title, text: text)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassCapsule()
    }

    private func save() {
        let tool = HomeStore.CustomTool(
            name: name.trimmingCharacters(in: .whitespaces),
            description: intro.trimmingCharacters(
                in: .whitespaces),
            path: address.trimmingCharacters(
                in: .whitespaces))
        store.saveCustomTool(tool, replacing: editing?.path)
        toast.show(editing == nil
                   ? "已添加\(tool.name)" : "已保存\(tool.name)")
        dismiss()
    }
}

/// 修改后台密码： old + new (+ confirm), verified server-side
/// against the stored hash; the paired token keeps working.
private struct ChangePasswordSheet: View {
    var toast: ToastCenter

    @Environment(\.dismiss) private var dismiss
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var busy = false
    @State private var error = ""

    private var canSubmit: Bool {
        !busy && !oldPassword.isEmpty
            && newPassword.count >= 6
            && newPassword == confirmPassword
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                field("老密码", text: $oldPassword)
                field("新密码（至少 6 位）", text: $newPassword)
                field("再输一次新密码", text: $confirmPassword)
                if !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    Task { await submit() }
                } label: {
                    Text(busy ? "修改中…" : "修改密码")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .yangGlassButton(prominent: true)
                .disabled(!canSubmit)
                Spacer()
            }
            .padding(YangLayout.margin)
            .background(YangBackground())
            .navigationTitle("后台密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func field(_ title: String,
                       text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassCapsule()
    }

    private func submit() async {
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await YangAPI.changeAdminPassword(
                old: oldPassword, new: newPassword)
            oldPassword = ""
            newPassword = ""
            confirmPassword = ""
            toast.show("后台密码已修改")
            dismiss()
        } catch let e {
            error = YangAPI.friendly(e)
            YangAPI.diag("admin_password_change_failed", error)
        }
    }
}
