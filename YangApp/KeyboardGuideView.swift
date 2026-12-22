import SwiftUI
import UIKit

/// YANG输入法：输入法单体的根页（全功能里从设置推入，
/// 保留系统返回）。核心顺序：键盘启用状态 / 打开系统
/// 设置 → 试打 → 完全离线说明。工具栏编辑在键盘内
/// 长按功能卡完成，这里不重复入口；权限在真正用到时
/// 由系统弹窗。普通打字与语音都不会使用在线语言模型。
struct KeyboardGuideView: View {
    /// Non-nil only as the keyboard single's root page:
    /// header gear opens 输入法设置， no back button.
    /// Pushed from full-app settings it stays nil and the
    /// system navigation back applies.
    var onOpenSettings: (() -> Void)? = nil
    @State private var testText = ""
    @State private var diagCopied = false
    /// Re-read on become-active so returning from system
    /// Settings refreshes the enable status.
    @State private var statusTick = 0

    private var isRoot: Bool { onOpenSettings != nil }

    /// iOS exposes no API for "is my keyboard enabled";
    /// the honest signal is the keyboard's own usage
    /// counters in the app group (written only when the
    /// keyboard actually ran). Zero = not seen yet, which
    /// is also what a freshly added keyboard shows until
    /// first use — the copy says exactly that.
    private var keyboardSeen: Bool {
        _ = statusTick
        let defaults = UserDefaults(
            suiteName: "group.com.yang.workbench")
            ?? .standard
        return ["keyboardUsed", "voicePartial", "voiceCorrected",
                "panelPage", "associationTap"].contains {
            defaults.integer(forKey: "yang-kb-diag-" + $0) > 0
        }
    }

    private var fullAccessSeen: Bool {
        _ = statusTick
        let defaults = UserDefaults(
            suiteName: "group.com.yang.workbench") ?? .standard
        return defaults.integer(forKey: "yang-kb-diag-fullAccessSeen") > 0
    }

    var body: some View {
        ZStack {
            YangBackground()
            VStack(spacing: 0) {
                if let onOpenSettings {
                    NativePageHeader(
                        title: "YANG输入法", onBack: nil) {
                        NativeSettingsGearButton(
                            action: onOpenSettings)
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading,
                               spacing: YangLayout.sectionGap) {
                        enableCard
                        setupCard
                        testCard
                        offlineCard
                        footer
                    }
                    .yangPageColumn()
                    .padding(.top, 8)
                }
                .scrollIndicators(.hidden)
            }
        }
        .foregroundStyle(YangTheme.text)
        .tint(YangTheme.accent)
        // Pushed from full-app settings: system title +
        // back. As a root page the native header above
        // owns the title, so the nav bar stays empty.
        .navigationTitle(isRoot ? "" : "YANG输入法")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear { statusTick += 1 }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didBecomeActiveNotification)) { _ in
            statusTick += 1
        }
    }

    // MARK: - 启用状态

    private var enableCard: some View {
        Button {
            if let url = URL(
                string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
            row(icon: "keyboard.fill",
                title: "YANG输入法",
                subtitle: keyboardSeen
                    ? "已启用 · 正在使用"
                    : "未检测到使用 · 添加后切到它打几个字") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(keyboardSeen
                              ? YangTheme.accent
                              : YangTheme.secondary.opacity(0.45))
                        .frame(width: 8, height: 8)
                    Text("打开系统设置")
                        .font(.subheadline)
                        .foregroundStyle(YangTheme.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            YangTheme.secondary.opacity(0.7))
                }
            }
            // 普通打字与完全访问分开记录：前者证明键盘
            // 真正用过，后者只在 hasFullAccess 为真时写入。
            // 系统不开放实时开关查询，权限变化以设置为准。
            Text(fullAccessSeen
                 ? "完全访问已确认 · 离线语音和剪贴板可用（权限变化以系统设置为准）"
                 : "完全访问未确认 · 打字无需开启，离线语音和剪贴板需要")
                .font(.caption)
                .foregroundStyle(YangTheme.secondary)
                .padding(.leading, 46)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity,
                       alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .yangGroupedCard()
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("三步开始使用")
                .font(.subheadline.weight(.semibold))
            stepRow(1, title: "添加 YANG 键盘",
                    detail: "系统设置 → 通用 → 键盘 → 键盘 → 添加新键盘")
            stepRow(2, title: "切换到 YANG",
                    detail: "打开下方试打区，按住地球键选择 YANG 键盘")
            stepRow(3, title: "按需开启完全访问",
                    detail: "普通打字不用开；离线语音、剪贴板需要")
        }
        .padding(.vertical, 12)
        .yangGroupedCard()
    }

    private func stepRow(_ number: Int, title: String,
                         detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(YangTheme.onAccent)
                .frame(width: 24, height: 24)
                .background(YangTheme.accent, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(YangTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var offlineCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("完全离线，不接入在线语言模型",
                  systemImage: "checkmark.shield.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YangTheme.accent)
            Text("词库、纠错、联想、常用语和文字整理都在本机完成。语音使用系统端上识别；设备不支持时会提示下载系统中文听写资源，不会自动转联网。")
                .font(.caption)
                .foregroundStyle(YangTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 12)
        .yangGroupedCard()
    }

    private func row<Trailing: View>(
        icon: String,
        title: String,
        subtitle: String?,
        @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(YangTheme.accent)
                .frame(width: 34, height: 34)
                .background(YangTheme.aurora.opacity(0.55),
                            in: RoundedRectangle(
                                cornerRadius: 10,
                                style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(YangTheme.secondary)
                }
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - 试打

    private var testCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("试一下 YANG 键盘", systemImage: "keyboard")
                .font(.subheadline.weight(.semibold))
            TextField("点这里，切换到 YANG 键盘试打",
                      text: $testText, axis: .vertical)
                .lineLimit(2...4)
                .textInputAutocapitalization(.never)
            if !testText.isEmpty {
                HStack {
                    Spacer()
                    Button("清空") { testText = "" }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YangTheme.accent)
                }
            }
        }
        .padding(.vertical, 12)
        .yangGroupedCard()
    }

    // MARK: - 页脚

    private var footer: some View {
        HStack(spacing: 6) {
            Text("YANG输入法 " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
            Text("·")
            Button(diagCopied ? "已复制" : "复制诊断") {
                UIPasteboard.general.string =
                    "YANG输入法诊断\n" + diagnosticsText
                diagCopied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    diagCopied = false
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(YangTheme.accent)
        }
        .font(.caption)
        .foregroundStyle(YangTheme.secondary)
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }

    private var diagnosticsText: String {
        let defaults = UserDefaults(
            suiteName: "group.com.yang.workbench")
            ?? .standard
        let items: [(String, String)] = [
            ("keyboardUsed", "键盘实际使用"),
            ("fullAccessSeen", "完全访问确认"),
            ("voicePartial", "语音实时识别"),
            ("voiceCorrected", "语音自动修正"),
            ("panelPage", "工具面板翻页"),
            ("associationTap", "联想词选用"),
        ]
        return items.map {
            "\($0.1)：\(defaults.integer(forKey: "yang-kb-diag-" + $0.0))"
        }.joined(separator: "\n")
    }
}
