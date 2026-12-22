import Foundation
import BackgroundTasks

/// Notification channel is user-selectable (Bark / YANG),
/// defaulting to Bark: Bark delivers to the lock screen
/// with no keep-alive and no battery cost, and its tap
/// opens a yang:// deep link. YANG mode only queues on the
/// server for the in-app notification list — still no
/// APNs registration, no silent-audio / location
/// keep-alive, no background polling either way.
///
/// What remains here is only the system-scheduled background
/// refresh that keeps the Honor local database current —
/// iOS decides when it runs, it is not a keep-alive.
final class PushManager {
    static let shared = PushManager()

    /// Default channel when the user has never chosen.
    static let defaultMode = "bark"
    /// The two selectable channels, in picker order.
    static let modes = ["bark", "yang"]

    /// Per-flavor BG identifier; must match the target's
    /// BGTaskSchedulerPermittedIdentifiers in Info.plist.
    static var refreshTaskID: String {
        (Bundle.main.bundleIdentifier
            ?? "com.yang.workbench") + ".refresh"
    }

    func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.refreshTaskID,
            using: nil
        ) { [weak self] task in
            guard let task = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleBackgroundRefresh(task)
        }
        scheduleBackgroundRefresh()
    }

    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(
            identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        scheduleBackgroundRefresh()
        // setTaskCompleted must be called exactly once; the
        // expiration handler and the sync completion race.
        let lock = NSLock()
        var completed = false
        func complete(_ success: Bool) {
            lock.lock()
            let first = !completed
            completed = true
            lock.unlock()
            if first { task.setTaskCompleted(success: success) }
        }
        task.expirationHandler = { complete(false) }
        Task {
            await HonorBackgroundSync.run()
            complete(true)
        }
    }
}
