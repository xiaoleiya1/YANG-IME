import SwiftUI
import UIKit

/// 云空间: 相册 + 文件 merged into one entry. A single glass
/// segmented capsule switches between the album and the drive;
/// both pages stay alive underneath so folder position, album
/// filter and scroll state survive switching back and forth.
/// All album/drive features live in AlbumView / DriveView.
enum CloudTab: String, Equatable {
    case album, files
}

struct CloudView: View {
    var initialTab: CloudTab
    /// nil = 云空间 single root page: no back button, the
    /// header gear opens 云空间设置 instead. Full app
    /// passes a back action and no gear.
    var onBack: (() -> Void)? = nil
    var onOpenSettings: (() -> Void)? = nil
    @State private var tab: CloudTab
    /// Tabs mount on first visit only (5.2): both pages
    /// used to load + render under opacity 0 from entry.
    @State private var visited: Set<CloudTab> = []
    @Namespace private var segmentGlass
    /// 上传队列是共享对象，云空间层能直接读：顶部
    /// 一行小字汇总（蓝图：顶部只留容量与上传状态）。
    /// 容量数字在 DriveView 内部（statsText），这里
    /// 不另发请求重复算。平时无上传就不占位。
    @ObservedObject private var uploadCenter =
        DriveUploadCenter.shared

    init(initialTab: CloudTab? = nil,
         onBack: (() -> Void)? = nil,
         onOpenSettings: (() -> Void)? = nil) {
        let stored = UserDefaults.standard
            .string(forKey: "yang-cloud-tab")
        let start = initialTab
            ?? CloudTab(rawValue: stored ?? "") ?? .album
        self.initialTab = start
        self.onBack = onBack
        self.onOpenSettings = onOpenSettings
        _tab = State(initialValue: start)
    }

    var body: some View {
        VStack(spacing: 0) {
            NativePageHeader(title: "云空间", onBack: onBack) {
                if let onOpenSettings {
                    NativeSettingsGearButton(
                        action: onOpenSettings)
                }
            }
            segment
                .padding(.horizontal, YangLayout.margin)
                .padding(.bottom, 8)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
                // Above both pages, always: the segment must
                // never lose a tap to a page underneath
                // （文件点不回相册， 2026-12-18).
                .zIndex(2)
            uploadSummary
            ZStack {
                if tab == .album || visited.contains(.album) {
                    // Embedded: Album/Drive suppress their
                    // own headers, so no dead back shows in
                    // the single; onBack only matters when
                    // 云空间 itself is a full-app sub-page.
                    AlbumView(embedded: true, onBack: onBack)
                        .opacity(tab == .album ? 1 : 0)
                        .allowsHitTesting(tab == .album)
                        .accessibilityHidden(tab != .album)
                        .zIndex(tab == .album ? 1 : 0)
                }
                if tab == .files || visited.contains(.files) {
                    DriveView(embedded: true, onBack: onBack)
                        .opacity(tab == .files ? 1 : 0)
                        .allowsHitTesting(tab == .files)
                        .accessibilityHidden(tab != .files)
                        .zIndex(tab == .files ? 1 : 0)
                }
            }
            .animation(YangMotion.page, value: tab)
        }
        .onAppear { visited.insert(tab) }
        .onChange(of: tab) { value in
            visited.insert(value)
            UserDefaults.standard.set(
                value.rawValue, forKey: "yang-cloud-tab")
        }
    }

    /// 上传状态小字：只在有排队/上传中/失败时出现，
    /// 点按切到文件页看明细（重试也在那边）。全部
    /// 完成就不显——异常才显状态。
    @ViewBuilder
    private var uploadSummary: some View {
        let uploads = uploadCenter.uploads
        let active = uploads.filter {
            $0.status == .queued || $0.status == .uploading
        }.count
        let failed = uploads.filter {
            $0.status == .failed
        }.count
        if active > 0 || failed > 0 {
            Button {
                YangAPI.haptic()
                withAnimation(YangMotion.spring) {
                    tab = .files
                }
            } label: {
                HStack(spacing: 6) {
                    if active > 0 {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName:
                            "exclamationmark.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    Text(uploadSummaryText(
                        active: active, failed: failed,
                        total: uploads.count))
                        .font(.caption)
                        .foregroundStyle(failed > 0
                                         && active == 0
                                         ? .red
                                         : YangTheme.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, YangLayout.margin)
                .padding(.bottom, 8)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                uploadSummaryText(active: active,
                                  failed: failed,
                                  total: uploads.count)
                + "，点按去文件页")
        }
    }

    private func uploadSummaryText(active: Int, failed: Int,
                                   total: Int) -> String {
        if active > 0, failed > 0 {
            return "正在上传 \(active) 个 · \(failed) 个失败"
                + "，去文件页重试"
        }
        if active > 0 {
            return "正在上传 \(active)/\(total) 个文件"
        }
        return "\(failed) 个文件上传失败，去文件页重试"
    }

    /// One wide glass capsule, two halves. Selected half gets
    /// the pale accent wash + semibold label (never a dark
    /// capsule hiding text), matching the home capsules.
    private var segment: some View {
        // Flat glass fill, no material band: the
        // ultraThinMaterial strip between the segment and
        // the search row read as an ugly frosted stripe
        // (2026-12-18). Selected half is a sliding
        // sky->mint capsule (matched geometry).
        HStack(spacing: 6) {
            segmentButton(.album, "相册",
                          "photo.on.rectangle.angled")
            segmentButton(.files, "文件",
                          "folder.fill")
        }
        .padding(5)
        .glassCard(radius: 24)
    }

    private func segmentButton(_ value: CloudTab, _ title: String,
                               _ symbol: String) -> some View {
        let selected = tab == value
        return HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
            Text(title)
                .font(.subheadline.weight(
                    selected ? .semibold : .regular))
        }
        .foregroundStyle(selected ? YangTheme.text
                                  : YangTheme.secondary)
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.vertical, 4)
        .background {
            if selected {
                Capsule(style: .continuous)
                    .fill(LinearGradient(
                        colors: [YangTheme.sky.opacity(0.35),
                                 YangTheme.mint.opacity(0.35)],
                        startPoint: .leading,
                        endPoint: .trailing))
                    .matchedGeometryEffect(
                        id: "cloudSegment",
                        in: segmentGlass)
            }
        }
        .contentShape(Rectangle())
        // Tap gesture, not Button: glass layers above a
        // button swallowed its taps on iOS 26; the gesture
        // on the full half always lands. Switching also
        // drops the file-search keyboard.
        .onTapGesture {
            guard !selected else { return }
            YangAPI.haptic()
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil, from: nil, for: nil)
            withAnimation(YangMotion.spring) { tab = value }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
