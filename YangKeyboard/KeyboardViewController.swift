import UIKit
import SwiftUI

/// YANG 键盘扩展入口（NSExtensionPrincipalClass）。
///
/// 6.2 输入修复：
/// - rootView 只建一次。旧版每次 viewWillAppear 都
///   换新 KeyboardView，@State 组字/面板/@StateObject
///   语音全被重置；完全访问/回车文案改为闭包现读。
/// - hosting 关掉安全区内缩（safeAreaRegions = []）：
///   键盘扩展里 hosting 默认吃 home indicator 安全区，
///   固定高度下底行被顶出可点区域，看得见点不着。
/// - 背景用实色浅灰（与键盘底一致），不再 clear：
///   透明区域在扩展里可能不接点击。
final class KeyboardViewController: UIInputViewController {

    private let settings = KBSettings()
    private var heightConstraint: NSLayoutConstraint?
    private var hosting: UIHostingController<KeyboardView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor { traits in
            // 与 KBColor.background 一致（高对比底色），
            // 大屏限宽居中时两侧留白不露异色。
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 18 / 255, green: 18 / 255,
                          blue: 20 / 255, alpha: 1)
                : UIColor(red: 214 / 255, green: 219 / 255,
                          blue: 228 / 255, alpha: 1)
        }

        let actions = KBActions(
            insert: { [weak self] text in
                self?.textDocumentProxy.insertText(text)
            },
            deleteBackward: { [weak self] in
                self?.textDocumentProxy.deleteBackward()
            },
            nextKeyboard: { [weak self] in
                self?.advanceToNextInputMode()
            },
            dismissKeyboard: { [weak self] in
                self?.dismissKeyboard()
            },
            openURL: { [weak self] urlString in
                self?.openHostApp(urlString)
            },
            setHeight: { [weak self] height in
                self?.applyHeight(CGFloat(height))
            },
            fullAccess: { [weak self] in
                self?.hasFullAccess ?? false
            },
            switchKey: { [weak self] in
                self?.needsInputModeSwitchKey ?? true
            },
            returnText: { [weak self] in
                self?.returnKeyLabel ?? "换行"
            },
            moveCursor: { [weak self] offset in
                // 空格左右滑移动光标。
                self?.textDocumentProxy
                    .adjustTextPosition(byCharacterOffset: offset)
            },
            consumePendingVoice: { [weak self] in
                // 主 App yang://voice 录好的待上屏文本：
                // 需完全访问才能读 App Group；无则返回
                // nil 且不清除（开完全访问后还能上屏）。
                guard self?.hasFullAccess == true
                else { return nil }
                return VoicePending.consume()
            },
            contextBefore: { [weak self] in
                // 密码框不读上下文（不学习/不联想）。
                guard self?.textDocumentProxy
                    .isSecureTextEntry != true else { return "" }
                return self?.textDocumentProxy
                    .documentContextBeforeInput ?? ""
            },
            isSecure: { [weak self] in
                self?.textDocumentProxy.isSecureTextEntry
                    == true
            })

        let host = UIHostingController(
            rootView: KeyboardView(settings: settings,
                                   actions: actions))
        host.view.backgroundColor = .clear
        if #available(iOS 16.4, *) {
            host.safeAreaRegions = []
        }
        host.additionalSafeAreaInsets = .zero
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(
                equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(
                equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(
                equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(
                equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        hosting = host

        let constraint = view.heightAnchor.constraint(
            equalToConstant: CGFloat(settings.height))
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        heightConstraint = constraint
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applyHeight(CGFloat(settings.height))
        refreshAppearance()
        // 通知 SwiftUI 层：消费主 App 语音 pending、
        // 刷新回车文案等现读状态。rootView 只建
        // 一次，onAppear 不保证每次出现都触发。
        NotificationCenter.default.post(
            name: .yangKeyboardWillAppear, object: nil)
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshAppearance()
        NotificationCenter.default.post(
            name: .yangKeyboardTextDidChange, object: nil)
    }

    private var returnKeyLabel: String {
        switch textDocumentProxy.returnKeyType {
        case .go: return "前往"
        case .search: return "搜索"
        case .send: return "发送"
        case .done: return "完成"
        case .next: return "下一项"
        case .continue: return "继续"
        case .join: return "加入"
        case .route: return "路线"
        case .emergencyCall: return "呼叫"
        default: return "换行"
        }
    }

    private func applyHeight(_ height: CGFloat) {
        // 上限 470：横屏/车载大屏实际高 = 基础高×档位
        // 系数（KBMetrics.effectiveHeight），视图按宽度
        // 换档时经 setHeight 同步到这里；旋转由
        // GeometryReader 宽度变化触发，无需在此监听。
        let clamped = min(max(height, 258), 470)
        heightConstraint?.constant = clamped
        view.setNeedsLayout()
    }

    private func refreshAppearance() {
        switch textDocumentProxy.keyboardAppearance {
        case .dark:
            overrideUserInterfaceStyle = .dark
        case .light:
            overrideUserInterfaceStyle = .light
        default:
            overrideUserInterfaceStyle = .unspecified
        }
    }

    /// 键盘扩展不能用 UIApplication 单例（扩展 API 禁用），
    /// 打开主 App 深链走响应链 openURL:（键盘扩展通行做法），
    /// 失败再退回 extensionContext.open。
    private func openHostApp(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        var responder: UIResponder? = self
        let selector = NSSelectorFromString("openURL:")
        while let current = responder {
            if current.responds(to: selector),
               current !== self {
                current.perform(selector, with: url)
                return
            }
            responder = current.next
        }
        extensionContext?.open(url, completionHandler: nil)
    }
}

extension Notification.Name {
    static let yangKeyboardWillAppear =
        Notification.Name("yangKeyboardWillAppear")
    static let yangKeyboardTextDidChange =
        Notification.Name("yangKeyboardTextDidChange")
}
