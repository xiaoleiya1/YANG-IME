import ActivityKit
import Foundation

/// Live Activity (灵动岛 / 锁屏) payload, shared by the app target
/// (starts/updates it) and the widget target (renders it) — see
/// project.yml, same pattern as Theme.swift.
///
/// Started locally by the app for agent / ongoing work; no push
/// updates, so no paid developer account is needed. Note the
/// activity only *shows* status — it does not keep the app alive.
@available(iOS 16.1, *)
struct YangActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// e.g. 通知接收中 / First 操作中
        var status: String
        /// Latest notification, split like the homepage card.
        var latestTitle: String
        var latestBody: String
        var serverOnline: Bool
        /// First operating the Android right now: the island
        /// switches from notification state to the live action
        /// (e.g. 打开应用 · 微信) with a counting-up timer, and
        /// switches back when idle. Optional so an activity
        /// started by an older build still decodes.
        var agentBusy: Bool?
        var agentText: String?
        /// Epoch seconds the current action started (timer).
        var agentSince: Double?
        /// Unified ongoing-task system (2026-12-15): whatever
        /// is in progress — First operating, photo backup,
        /// upload/download, remote streaming — shows on the
        /// island; several at once merge by priority (top one
        /// shown, count = how many are running) and each ends
        /// automatically on completion.
        var ongoingTitle: String?
        var ongoingDetail: String?
        /// 0...1, or nil when indeterminate.
        var ongoingProgress: Double?
        var ongoingCount: Int?
    }

    var name: String = "YANG"
}
