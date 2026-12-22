import SwiftUI

/// App shell: every screen is native — home, notifications, remote
/// control, drive, admin. No web view, no JS bridge. Deep links
/// (notification / widget taps) map onto the native routes.
/// Pairing is owner-initiated from the remote page's + button
/// (four-digit code); no pairing dialog pops from a push.
struct ContentView: View {
    @StateObject private var store = HomeStore()
    @ObservedObject private var ongoing = OngoingStore.shared
    @StateObject private var approvals = ApprovalCenter()
    private let flavor = YangFlavor.current
    @State private var route: Route

    init() {
        _route = State(initialValue:
            Self.initialRoute(YangFlavor.current))
    }

    private static func initialRoute(
        _ flavor: YangFlavor) -> Route {
        switch flavor {
        case .full: return .home
        case .notify: return .notify
        case .keyboard: return .keyboard
        case .cloud: return .cloud(.album)
        case .remote: return .remote
        case .honor: return .honor
        case .accounting: return .accounting
        case .admin: return .admin
        }
    }

    /// 8.1: a single app's root page has no back button at
    /// all (nil onBack); only full-app sub-pages go back home.
    private var backAction: (() -> Void)? {
        flavor.isFull ? { route = .home } : nil
    }

    /// Each single opens its own filtered settings sheet
    /// from the gear in its root page header.
    private func openSettings() { activeSheet = .settings }

    /// The floating ongoing-task capsule only shows tasks
    /// of this product: full shows all, cloud its album /
    /// drive tasks; other singles never float another
    /// module's backup/upload/agent status over their page.
    private func ongoingBelongsHere(
        _ task: OngoingStore.Task) -> Bool {
        if flavor.isFull { return true }
        return flavor == .cloud
            && (task.route == "album" || task.route == "drive")
    }
    @State private var activeSheet: Sheet?
    @State private var browserURL: BrowserURL?
    @AppStorage("yang-immersive") private var immersive = false
    /// Remote fullscreen (viewer-owned): the shell hides
    /// the status bar for it and must not clip its
    /// picture at the safe-area bounds.
    @ObservedObject private var remoteFullscreen =
        RemoteFullscreenState.shared
    /// Day/night preference, switched from the home header
    /// capsule (no settings row). Auto follows the system.
    @AppStorage(YangThemeMode.storageKey)
    private var themeModeRaw = YangThemeMode.auto.rawValue

    private var themeMode: YangThemeMode {
        YangThemeMode(rawValue: themeModeRaw) ?? .auto
    }

    enum Route: Equatable {
        case home
        case notify
        case keyboard
        case remote
        case cloud(CloudTab)
        case honor
        case accounting
        case admin
    }

    private enum Sheet: Identifiable {
        case settings, voice
        var id: Self { self }
    }

    var body: some View {
        ZStack {
            YangBackground()
            Group {
                switch route {
                case .home:
                    HomeView(
                        store: store,
                        onOpenRemote: {
                            if flavor.isFull { route = .remote }
                        },
                        onOpenCloud: {
                            if flavor.isFull { route = .cloud($0) }
                        },
                        onOpenHonor: {
                            if flavor.isFull { route = .honor }
                        },
                        onOpenAccounting: {
                            if flavor.isFull {
                                route = .accounting
                            }
                        },
                        onOpenSettings: { activeSheet = .settings })
                case .notify:
                    // Notify single: notifications are the
                    // product itself, full-screen root page —
                    // never the full app's home.
                    NotificationsView(
                        store: store, onBack: nil,
                        onOpenSettings: openSettings)
                case .keyboard:
                    KeyboardGuideView(
                        onOpenSettings: openSettings)
                case .remote:
                    RemoteView(onBack: backAction,
                               onOpenSettings: openSettings)
                case .cloud(let tab):
                    CloudView(
                        initialTab: tab, onBack: backAction,
                        onOpenSettings: flavor.isFull
                            ? nil : openSettings)
                    .id(tab)
                case .honor:
                    HonorView(onBack: backAction,
                              onOpenSettings: openSettings)
                case .accounting:
                    AccountingView(onBack: backAction,
                                   onOpenSettings: openSettings)
                case .admin:
                    AdminView(store: store,
                              onBack: backAction,
                              onOpenSettings: openSettings)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Never clip the remote page: this frame is
            // the safe area, and the viewer's picture
            // deliberately expands past it (bottom edge
            // in normal mode, the whole display in
            // fullscreen) -- clipping here cut the
            // picture's top/bottom off at the safe-area
            // bounds no matter what the viewer did.
            .clippedIf(route != .remote)
            .transition(.opacity)
            // Unified ongoing-task capsule: floats over every
            // page while something is in progress (backup /
            // upload / download / streaming / First operating).
            // On the remote page the agent task is already the
            // FirstStatusCapsule, so it is not duplicated.
            // Hidden on the remote page entirely: the list
            // has FirstStatusCapsule, and the viewer is a
            // fullscreen picture nothing may overlay (the
            // streaming task used to float over it). The
            // island still carries every task there.
            // Home carries ongoing status in its top-left live
            // capsule instead; other pages float it here.
            if let task = ongoing.top, route != .remote,
               route != .home, ongoingBelongsHere(task) {
                VStack {
                    OngoingCapsule(task: task,
                                   count: ongoing.tasks.count) {
                        route = task.route == "album"
                            ? .cloud(.album)
                            : task.route == "drive"
                                ? .cloud(.files) : .remote
                    }
                    Spacer()
                }
                .padding(.top, 8)
                .transition(.move(edge: .top)
                    .combined(with: .opacity))
            }
        }
        .animation(YangMotion.spring, value: ongoing.top?.id)
        .animation(YangMotion.page, value: route)
        .statusBarHidden((flavor.isFull && immersive)
                         || remoteFullscreen.isFullscreen)
        // Home-header day/night preference; auto (nil) follows
        // the system. The dynamic YangTheme tokens do the rest.
        .preferredColorScheme(themeMode.colorScheme)
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .settings:
                    SettingsView(store: store) {
                        // 后台 entry exists only in full
                        // settings; the admin single's root
                        // page already is the backend.
                        activeSheet = nil
                        if flavor.isFull { route = .admin }
                    }
                case .voice:
                    // yang://voice：键盘语音兜底录音页，
                    // 打开自动录，识别后存 pending，
                    // 回原 App 打开键盘自动上屏。
                    VoiceCaptureView()
                }
            }
            // Sheets don't inherit the presenter's scheme.
            .yangThemeScheme()
        }
        .approvalDialogs(approvals)
        .inAppBrowser($browserURL)
        .onAppear {
            YangAPI.diag("app_launch")
            if let url = PendingDeepLink.consume() {
                open(url)
            }
        }
        .onOpenURL { url in open(url) }
        .onReceive(NotificationCenter.default.publisher(
            for: .yangOpenURL)) { note in
            if let url = note.object as? URL { open(url) }
        }
    }

    /// Full app: notifications live in the home bottom
    /// sheet; deep links land on home and pop the sheet
    /// (posted after home mounts so the receiver exists).
    /// Notify single: its root page is the notification
    /// list itself.
    private func openNotificationsSheet() {
        if flavor == .notify {
            route = .notify
            store.fetchHistory()
            return
        }
        guard flavor.isFull else { return }
        route = .home
        store.fetchHistory()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(
                name: .yangHomeCard, object: "notifications")
        }
    }

    private static func allowedHosts(
        _ flavor: YangFlavor) -> Set<String> {
        switch flavor {
        case .full: return []
        case .keyboard:
            return ["keyboard", "voice", "settings", "home"]
        case .cloud:
            return ["cloud", "drive", "files", "album",
                    "settings", "home"]
        case .remote:
            return ["remote", "android-control",
                    "settings", "home"]
        case .honor:
            return ["honor", "settings", "home"]
        case .accounting:
            return ["accounting", "settings", "home"]
        case .notify:
            // Only its own product: no home cards
            // (weather/sunset/server/greeting are the
            // full app's home, not this app's).
            return ["notifications", "home", "settings"]
        case .admin:
            return ["admin", "settings", "home"]
        }
    }

    /// Route an incoming URL (notification tap, widget) onto the
    /// native screens. The server still sends web-shaped URLs in
    /// push payloads; they are only ever interpreted, never loaded.
    private func open(_ url: URL) {
        _ = PendingDeepLink.consume()
        // Route changes happen under an open sheet otherwise.
        activeSheet = nil
        browserURL = nil
        // Widget taps: <scheme>://notifications|home|...
        // Single apps also accept yang:// (old pushes) but
        // only act on their own hosts; the rest is ignored
        // so a tap never escapes into another module.
        if url.scheme == "yang"
            || url.scheme == flavor.scheme {
            if !flavor.isFull,
               !Self.allowedHosts(flavor).contains(
                   url.host ?? "") {
                return
            }
            switch url.host {
            case "notifications":
                openNotificationsSheet()
            case "weather", "sunset", "server", "greeting":
                route = .home
                NotificationCenter.default.post(
                    name: .yangHomeCard, object: url.host)
            case "android-control":
                // 1.0: Android phone retired; old widget /
                // push links land on the Windows list.
                route = .remote
            case "remote":
                let query = URLComponents(url: url,
                    resolvingAgainstBaseURL: false)?
                    .queryItems ?? []
                PendingRemoteNotification.nid = query.first(
                    where: { $0.name == "nid" })?.value
                PendingRemoteNotification.pkg = query.first(
                    where: { $0.name == "pkg" })?.value
                route = .remote
            case "drive", "files": route = .cloud(.files)
            case "album": route = .cloud(.album)
            case "cloud": route = .cloud(
                url.path == "/album" ? .album : .files)
            case "honor": route = .honor
            case "accounting":
                if url.path == "/add" {
                    let query = URLComponents(url: url,
                        resolvingAgainstBaseURL: false)?
                        .queryItems ?? []
                    LedgerStore.pendingAdd = Dictionary(
                        query.map { ($0.name, $0.value ?? "") },
                        uniquingKeysWith: { _, last in last })
                }
                route = .accounting
            case "admin": route = .admin
            case "scan", "relay":
                // 1.0: 扫码中转 removed with the Android
                // phone; old links land home.
                route = Self.initialRoute(flavor)
            case "home":
                route = Self.initialRoute(flavor)
            case "keyboard":
                if flavor == .keyboard {
                    route = .keyboard
                } else {
                    // 8.2: 输入法完全独立，全功能不带键盘；
                    // 跳 YANG输入法 App（没装则静默留在本页，
                    // 下载页有入口）。
                    if let target = URL(
                        string: "yangkeyboard://keyboard") {
                        UIApplication.shared.open(target)
                    }
                }
            case "voice":
                if flavor == .keyboard {
                    // 键盘语音兜底：直达录音页自动开始。
                    activeSheet = .voice
                } else if let target = URL(
                    string: "yangkeyboard://voice") {
                    UIApplication.shared.open(target)
                }
            case "settings": activeSheet = .settings
            default:
                route = Self.initialRoute(flavor)
            }
            return
        }
        // 8.2: retired single-app schemes land on the same
        // page inside the full app (cloud/remote/honor/
        // accounting/notify/admin merged back).
        if flavor.isFull,
           ["yangcloud", "yangremote", "yanghonor",
            "yangaccounting", "yangnotify", "yangadmin"]
            .contains(url.scheme ?? ""),
           var comps = URLComponents(
               url: url, resolvingAgainstBaseURL: false) {
            comps.scheme = "yang"
            if let rewritten = comps.url { open(rewritten) }
            return
        }
        // External links (e.g. from a push) browse in-app.
        if (url.scheme == "http" || url.scheme == "https"),
           url.host != "113.44.75.227" {
            browserURL = BrowserURL(url: url)
            return
        }
        let fragment = url.fragment ?? ""
        if fragment.hasPrefix("pair=") {
            // Legacy pairing push link: the approval channel is
            // retired; land on the remote page, where the +
            // button takes the four-digit code instead.
            if flavor.isFull || flavor == .remote {
                route = .remote
            }
            return
        }
        if fragment.hasPrefix("auth=") {
            // Legacy web-admin login link: backend is in-app only.
            if flavor.isFull || flavor == .admin {
                route = .admin
            }
            return
        }
        if !flavor.isFull {
            let hostForPath: [String: String] = [
                "/tools/remote/": "remote",
                "/tools/remote": "remote",
                "/tools/drive/": "drive",
                "/tools/drive": "drive",
                "/tools/album/": "album",
                "/tools/album": "album",
                "/tools/cloud/": "cloud",
                "/tools/cloud": "cloud",
                "/tools/honor/": "honor",
                "/tools/honor": "honor",
                "/tools/accounting/": "accounting",
                "/tools/accounting": "accounting",
                "/admin/": "admin", "/admin": "admin",
                "": "notifications", "/": "notifications",
            ]
            let host = hostForPath[url.path]
                ?? "notifications"
            guard Self.allowedHosts(flavor).contains(host)
            else { return }
        }
        switch url.path {
        case "", "/":
            openNotificationsSheet()
        case "/tools/remote/", "/tools/remote":
            route = .remote
        case "/tools/drive/", "/tools/drive":
            route = .cloud(.files)
        case "/tools/album/", "/tools/album":
            route = .cloud(.album)
        case "/tools/cloud/", "/tools/cloud":
            route = .cloud(.album)
        case "/tools/honor/", "/tools/honor":
            route = .honor
        case "/tools/accounting/", "/tools/accounting":
            route = .accounting
        case "/admin/", "/admin":
            route = .admin
        default:
            // Unknown workbench path: notification sheet is
            // the safest landing spot (push taps are records).
            openNotificationsSheet()
        }
    }
}

private extension View {
    /// `.clipped()` only when `condition` holds (the
    /// remote page must paint past the safe-area frame).
    @ViewBuilder
    func clippedIf(_ condition: Bool) -> some View {
        if condition {
            clipped()
        } else {
            self
        }
    }
}
