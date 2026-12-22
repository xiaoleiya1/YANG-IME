import ActivityKit
import SwiftUI
import WidgetKit

/// Live Activity rendering: Dynamic Island (compact / minimal /
/// expanded) and the lock-screen banner. Pure-white base with the
/// same sky/mint/warm palette as the app; tapping opens YANG
/// via the yang:// scheme. While First is operating the Android
/// the island shows the live action + counting-up timer instead
/// of the notification state, then falls back when idle.
@available(iOS 16.1, *)
struct YangLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: YangActivityAttributes.self) { context in
            // Lock screen / banner.
            HStack(spacing: 12) {
                logo(size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("YANG")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YangTheme.text)
                        Text(context.state.status)
                            .font(.caption)
                            .foregroundStyle(YangTheme.secondary)
                        Spacer(minLength: 0)
                        serverDot(context.state.serverOnline)
                    }
                    if let title = context.state.ongoingTitle,
                       !title.isEmpty {
                        ongoingLine(context.state, onIsland: false)
                    } else if context.state.agentBusy == true {
                        HStack(spacing: 6) {
                            Text(agentLine(context.state))
                                .font(.footnote)
                                .foregroundStyle(YangTheme.text)
                                .lineLimit(1)
                            agentTimer(context.state)
                        }
                    } else {
                        Text(latestLine(context.state))
                            .font(.footnote)
                            .foregroundStyle(YangTheme.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .padding(14)
            // Dynamic token, paired with the YangTheme text
            // above: the old fixed near-white tint left
            // dark-mode (near-white) text unreadable on it.
            // The island keeps its own white-on-black text.
            .activityBackgroundTint(YangTheme.background.opacity(0.94))
            .activitySystemActionForegroundColor(YangTheme.accent)
            .widgetURL(YangLink.scheme == "yangnotify"
                ? YangLink.notifications
                : URL(string: context.state.agentBusy == true
                    ? "yang://remote"
                    : "yang://notifications"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    logo(size: 36)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 5) {
                        serverDot(context.state.serverOnline)
                        Text(context.state.serverOnline
                             ? "服务器在线" : "服务器离线")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let title = context.state.ongoingTitle,
                       !title.isEmpty {
                        ongoingLine(context.state, onIsland: true)
                            .padding(.horizontal, 4)
                    } else if context.state.agentBusy == true {
                        HStack(spacing: 6) {
                            Text(agentLine(context.state))
                                .font(.footnote)
                                .lineLimit(1)
                            agentTimer(context.state)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 4)
                    } else {
                        Text(latestLine(context.state))
                            .font(.footnote)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }
            } compactLeading: {
                logo(size: 22)
            } compactTrailing: {
                if let progress = context.state.ongoingProgress {
                    Text("\(Int(min(1, max(0, progress)) * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(YangTheme.mint)
                } else if context.state.agentBusy == true {
                    // Operating: counting-up timer, no updates
                    // needed from the app for it to tick.
                    agentTimer(context.state)
                } else if context.state.ongoingTitle != nil {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 13))
                        .foregroundStyle(YangTheme.skyLight)
                } else {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(YangTheme.skyLight)
                }
            } minimal: {
                logo(size: 22)
            }
            .widgetURL(YangLink.scheme == "yangnotify"
                ? YangLink.notifications
                : URL(string: context.state.agentBusy == true
                    ? "yang://remote"
                    : "yang://notifications"))
            .keylineTint(YangTheme.mint)
        }
    }

    private func logo(size: CGFloat) -> some View {
        Image("YangLogo")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
    }

    private func serverDot(_ online: Bool) -> some View {
        Circle()
            .fill(online ? YangTheme.accent : Color.red)
            .frame(width: 8, height: 8)
    }

    /// Top ongoing task: title · detail, progress bar when
    /// determinate, "+N" when several tasks merged.
    @ViewBuilder
    private func ongoingLine(
        _ state: YangActivityAttributes.ContentState,
        onIsland: Bool) -> some View {
        // Island is always black (white text); the lock
        // banner follows the theme tokens.
        let primary: Color = onIsland ? .white : YangTheme.text
        let secondary: Color = onIsland
            ? .white.opacity(0.65) : YangTheme.secondary
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(state.ongoingTitle ?? "")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(primary)
                    .lineLimit(1)
                if let detail = state.ongoingDetail,
                   !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                }
                if state.agentBusy == true {
                    agentTimer(state)
                }
                if let count = state.ongoingCount, count > 1 {
                    Text("+\(count - 1)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(secondary)
                }
                Spacer(minLength: 0)
            }
            if let progress = state.ongoingProgress {
                ProgressView(value: progress)
                    .tint(YangTheme.accent)
            }
        }
    }

    private func agentLine(
        _ state: YangActivityAttributes.ContentState) -> String {
        let text = state.agentText ?? ""
        return text.isEmpty ? "First 操作中" : text
    }

    /// Elapsed time of the current action; the system ticks it
    /// locally, so it stays live even between app updates.
    @ViewBuilder
    private func agentTimer(
        _ state: YangActivityAttributes.ContentState) -> some View {
        if let since = state.agentSince, since > 0 {
            Text(Date(timeIntervalSince1970: since), style: .timer)
                .font(.caption.monospacedDigit())
                .foregroundStyle(YangTheme.accent)
                .frame(maxWidth: 52)
        }
    }

    private func latestLine(
        _ state: YangActivityAttributes.ContentState) -> String {
        let parts = [state.latestTitle, state.latestBody]
            .filter { !$0.isEmpty }
        return parts.isEmpty ? "暂无新通知" : parts.joined(separator: "：")
    }
}
