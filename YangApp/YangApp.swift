import SwiftUI
import UserNotifications
import WidgetKit

@main
struct YangApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Notification actions: 打开 jumps to the record's
        // page, 已读 clears the badge without opening.
        let open = UNNotificationAction(
            identifier: "yang.open", title: "打开",
            options: [.foreground])
        let read = UNNotificationAction(
            identifier: "yang.read", title: "已读",
            options: [])
        UNUserNotificationCenter.current()
            .setNotificationCategories([
                UNNotificationCategory(
                    identifier: "yang.notify",
                    actions: [open, read],
                    intentIdentifiers: [], options: [])
            ])
        // Notification channel defaults to Bark; no APNs
        // registration, no queue polling, no keep-alive in
        // either Bark or YANG mode (2026-12-18).
        PushManager.shared.registerBackgroundRefresh()
        // Roomier shared cache for avatars/icons (5.2).
        URLCache.shared = URLCache(
            memoryCapacity: 16 * 1024 * 1024,
            diskCapacity: 64 * 1024 * 1024)
        // 屏幕常亮 is persisted, but was only applied when the toggle
        // changed in settings, so it silently reset on every launch.
        // 8.1: keep-awake is a full/remote setting only; a
        // stale stored value must not light up other singles.
        UIApplication.shared.isIdleTimerDisabled =
            (YangFlavor.current.isFull
             || YangFlavor.current == .remote)
            && UserDefaults.standard.bool(
                forKey: "yang-keep-awake")
        // First live status: one long-poll loop feeding the
        // remote-page capsule and the Dynamic Island. Runs
        // from launch so the island is already correct when
        // the user leaves the app mid-operation. Full/remote
        // only (F1): agent/status is the remote project's
        // namespace, so other singles must not start the
        // poll at all (it would only earn cross-project
        // blocks and burn battery for a capsule they lack).
        // LAN browsing starts from the remote page, not here:
        // launch already prompts for notifications and (on the
        // home screen) location, and a third local-network
        // prompt before the user has seen the app teaches
        // nothing about why it is needed.
        return true
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Last foreground moment before leaving: make sure the
        // Live Activity is up (notifications on) or ended
        // (off). ActivityKit will not start one from the
        // background, so this cannot wait until exit.
        LiveActivityManager.shared.apply()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        // Opening the app refreshes the widget; the badge is
        // NOT cleared here — HomeStore.syncBadge() sets it
        // to the real unread count after the history fetch,
        // and opening the notification sheet marks read.
        // (Clearing blindly here was why the badge and the
        // actual notifications disagreed.)
        // Throttled (5.2): every activation used to reload
        // all widget timelines; HomeStore reloads on real
        // changes, this is just a freshness backstop.
        if Date().timeIntervalSince(lastWidgetReload) > 300 {
            lastWidgetReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private var lastWidgetReload = Date.distantPast

    // Show notifications while the app is in the foreground too.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Server switch off means off, foreground included.
        UserDefaults.standard.register(
            defaults: ["yang-notifications-on": true])
        guard UserDefaults.standard.bool(
            forKey: "yang-notifications-on") else { return [] }
        // No .badge in the foreground: the payload badge is
        // a constant, HomeStore owns the real unread count.
        return [.banner, .sound]
    }

    // Tapping a notification routes to the matching native screen.
    // On cold launch ContentView may not exist yet, so the URL is
    // parked in PendingDeepLink and consumed when it appears.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        if response.actionIdentifier == "yang.read" {
            // 已读 action: badge clears, app stays closed.
            // HomeStore re-syncs from last-read on next open
            // via the timestamp parked here.
            UserDefaults.standard.set(
                Date().timeIntervalSince1970,
                forKey: "yang-notify-last-read")
            await MainActor.run {
                UIApplication.shared
                    .applicationIconBadgeNumber = 0
            }
            return
        }
        let urlString = response.notification.request.content
            .userInfo["url"] as? String
        let url = urlString.flatMap(URL.init(string:))
            ?? URL(string: "https://113.44.75.227/#notifications")!
        await MainActor.run { PendingDeepLink.open(url) }
    }
}

extension Notification.Name {
    /// Deep link to route onto a native screen (notification tap).
    static let yangOpenURL = Notification.Name("yangOpenURL")
    /// Widget tap asking home to show a card (weather/sunset/server).
    static let yangHomeCard = Notification.Name("yangHomeCard")
    /// Android pairing just succeeded via the remote page's
    /// code entry; pairing-status surfaces refresh at once
    /// instead of showing the stale unpaired state.
    static let yangAndroidPaired =
        Notification.Name("yangAndroidPaired")
}

/// Deep link waiting for ContentView (notification/widget tap on
/// cold launch arrives before the shell exists).
enum PendingDeepLink {
    static var url: URL?

    static func open(_ url: URL) {
        self.url = url
        NotificationCenter.default.post(name: .yangOpenURL, object: url)
    }

    static func consume() -> URL? {
        defer { url = nil }
        return url
    }
}
