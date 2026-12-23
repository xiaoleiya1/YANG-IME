import SwiftUI
import UIKit
import WebKit

/// YANG 键盘主界面（6.3 输入法完全重构）：
/// 浅灰底 + 白键（圆角 10、轻阴影）+ 灰功能键，
/// 深色模式适配；默认九宫格（T9），可切 26 键拼音 /
/// 英文 26 键（键盘选择面板，持久化）。
/// 工具栏固定：Y 标识展开功能 + 语音/表情/剪贴板
/// + 右侧收起；每个功能只有一个入口，功能面板
/// 两页不重复、也不与工具栏重复（7.1 去重复）。
/// 左上按钮展开 4×2 大卡功能面板，再点收回键盘。
///
/// 输入上屏链路（6.3 新引擎 ImeEngine）：
/// - DP 切分整句候选置首，候选带 consumed：选
///   候选只消耗一段，剩余组字继续出候选，连续
///   打长句永不无候选；组字串显示切分 ni'hao'ma。
/// - 顶栏同高 morph：工具栏/候选栏/语音条同为
///   44 高互相淡入滑动，不跳版；候选可横滑，右
///   侧箭头展开候选网格；首选高亮。
/// - 按键按下缩放+变色 spring，26 键气泡预览、
///   上滑/长按出数字符号，空格左右滑移光标，
///   删除长按连删加速，面板切换滑动淡入。
/// - 语音：WebView getUserMedia 采集 PCM 喂系统
///   识别（原生录音在扩展被系统禁），失败明确
///   报错并可跳主 App yang://voice 兜底，回来
///   打开键盘自动上屏 pending。
/// - 液态玻璃：iOS 26 原生 glassEffect（interactive
///   一律关——旧版 interactive 覆盖层在扩展里可能吞/
///   延迟点击；按压反馈走 ButtonStyle）用于顶栏、
///   候选、气泡等焦点控件，GlassEffectContainer +
///   glassEffectID 让主动作在工具栏/候选首选/语音
///   上屏之间液态形变；键帽用拟真玻璃渐变+镜面高光
///   （逐键原生玻璃在扩展里费电费内存、糊键界）。
///   低版本 ultraThinMaterial 兜底；开「降低透明度」
///   自动退回实色保对比。极光底色给玻璃折射层次，
///   静态绘制不跑动画。
/// - 键高用弹性布局填满，不再固定高度算溢出裁切。
/// - 普通 iPhone 键盘尺寸（KBMetrics 固定规格）：
///   顶栏 44、底行 50、命中区 ≥44、高对比
///   （深字+键边框+首选实色），不做大屏放大。
/// - 控制器不再每次出现重建 rootView（会清组字与
///   状态），且关掉 hosting 安全区内缩（底行被顶出
///   可点区域）。打字不需要完全访问。

enum KBLayout: String, CaseIterable {
    case t9, qwerty, wubi, shuangpin, english
    var label: String {
        switch self {
        case .t9: return "九宫格"
        case .qwerty: return "26键拼音"
        case .wubi: return "五笔"
        case .shuangpin: return "双拼"
        case .english: return "英文"
        }
    }
    var detail: String {
        switch self {
        case .t9: return "默认 · 按数字键组拼音选词"
        case .qwerty: return "全键盘敲拼音选词"
        case .wubi: return "五笔编码选词"
        case .shuangpin: return "小鹤双拼选词"
        case .english: return "26键英文直接上屏"
        }
    }
}

enum KBPanel: Equatable {
    case feature, emoji, clipboard, phrases
    case voice, settings, keyboardSelect, numbers
    case candidates, textTools
}

/// 键盘设置，存 App Group 与主 App 共享
/// （无完全访问时退回标准 defaults，照样持久化在本机）。
final class KBSettings: ObservableObject {
    static let suite = "group.com.yang.workbench"
    private let defaults: UserDefaults

    @Published var height: Double {
        didSet { defaults.set(height, forKey: "yang-kb-height") }
    }
    /// 默认九宫格；用户在键盘选择里改过才变，持久化。
    @Published var layout: KBLayout {
        didSet {
            defaults.set(layout.rawValue,
                         forKey: "yang-kb-layout")
            if layout != .english {
                lastChineseLayout = layout
                defaults.set(layout.rawValue,
                             forKey: "yang-kb-layout-zh")
            }
        }
    }
    /// 中/英切换回来时恢复的中文键盘（九宫格/26键），
    /// 不再一律跳回九宫格。
    private(set) var lastChineseLayout: KBLayout
    // 7.4 候选权重开关（与 ImeEngine 同 key）。
    @Published var fuzzy: Bool {
        didSet { defaults.set(fuzzy, forKey: "yang-kb-fuzzy") }
    }
    @Published var hotwords: Bool {
        didSet { defaults.set(hotwords,
                              forKey: "yang-kb-hotwords") }
    }
    @Published var emojiAssoc: Bool {
        didSet { defaults.set(emojiAssoc,
                              forKey: "yang-kb-emoji-assoc") }
    }
    @Published var learning: Bool {
        didSet { defaults.set(learning,
                              forKey: "yang-kb-learning") }
    }
    /// 震动/视觉反馈强度 0关 1弱 2中 3强。
    @Published var hapticLevel: Int {
        didSet { defaults.set(hapticLevel,
                              forKey: "yang-kb-haptic-level") }
    }

    init() {
        defaults = UserDefaults(suiteName: Self.suite) ?? .standard
        let h = defaults.double(forKey: "yang-kb-height")
        height = h >= 250 && h <= 390 ? h : 308
        let savedLayout = KBLayout(
            rawValue: defaults.string(
                forKey: "yang-kb-layout") ?? "") ?? .t9
        layout = savedLayout
        let savedZh = KBLayout(
            rawValue: defaults.string(
                forKey: "yang-kb-layout-zh") ?? "")
        lastChineseLayout = (savedZh != nil
            && savedZh != .english) ? savedZh!
            : (savedLayout != .english ? savedLayout : .t9)
        fuzzy = defaults.object(forKey: "yang-kb-fuzzy")
            as? Bool ?? true
        hotwords = defaults.object(forKey: "yang-kb-hotwords")
            as? Bool ?? true
        emojiAssoc = defaults.object(
            forKey: "yang-kb-emoji-assoc") as? Bool ?? true
        learning = defaults.object(forKey: "yang-kb-learning")
            as? Bool ?? true
        let hl = defaults.object(forKey: "yang-kb-haptic-level")
            as? Int ?? 1
        hapticLevel = min(max(hl, 0), 3)
    }

    static func sharedDefaults() -> UserDefaults {
        UserDefaults(suiteName: suite) ?? .standard
    }
}

/// 视图 → 控制器动作。完全访问/切键盘键/回车文案用
/// 闭包现读，控制器只建一次 rootView，不清状态。
struct KBActions {
    var insert: (String) -> Void
    var deleteBackward: () -> Void
    var nextKeyboard: () -> Void
    var dismissKeyboard: () -> Void
    var openURL: (String) -> Void
    var setHeight: (Double) -> Void
    var fullAccess: () -> Bool
    var switchKey: () -> Bool
    var returnText: () -> String
    var moveCursor: (Int) -> Void
    var consumePendingVoice: () -> String?
    var contextBefore: () -> String
    /// 密码框（isSecureTextEntry）：不学习、不联想、
    /// 不记剪贴板。iOS 多数密码框只给系统键盘，
    /// 这里再兜一层。
    var isSecure: () -> Bool = { false }

    var hasFullAccess: Bool { fullAccess() }
    var needsSwitchKey: Bool { switchKey() }
    var returnLabel: String { returnText() }
}

/// 高对比规格：底与白键、灰键
/// 三者拉开明度差，键面加 border 描边；正文近黑/纯白，
/// 次级文字不再用浅灰。accent 只做文字/图标色（深色
/// 模式提亮），accentFill 做实色底（两模式同深蓝，
/// 白字对比度足够），避免浅蓝底白字看不清。
enum KBColor {
    private static func dyn(_ light: (CGFloat, CGFloat, CGFloat),
                            _ dark: (CGFloat, CGFloat, CGFloat))
        -> Color {
        Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark
                ? dark : light
            return UIColor(red: c.0 / 255, green: c.1 / 255,
                           blue: c.2 / 255, alpha: 1)
        })
    }
    static let background = dyn((214, 219, 228), (18, 18, 20))
    static let keyWhite = dyn((255, 255, 255), (44, 44, 48))
    static let keyGray = dyn((178, 186, 200), (74, 74, 82))
    static let text = dyn((10, 12, 16), (255, 255, 255))
    static let secondary = dyn((58, 66, 80), (214, 214, 222))
    static let accent = dyn((0, 84, 205), (122, 192, 255))
    static let accentFill = dyn((0, 84, 205), (0, 92, 204))
    static let border = dyn((146, 156, 172), (112, 112, 122))
}

/// 普通 iPhone 键盘规格：固定尺寸，不按屏幕宽度
/// 放大、不限宽居中。侧载到 iPhone 使用。
struct KBMetrics {
    var topBarHeight: CGFloat { 44 }
    var bottomHeight: CGFloat { 50 }
    var keySpacing: CGFloat { 5 }
    var sideKeyWidth: CGFloat { 52 }
    var t9SideWidth: CGFloat { 56 }
    var returnWidth: CGFloat { 64 }
    var returnLongWidth: CGFloat { 80 }
    var toolbarButton: CGFloat { 44 }
    var letterFont: CGFloat { 22 }
    var t9Font: CGFloat { 18 }
    var grayFont: CGFloat { 16 }
    var candidateFont: CGFloat { 18 }
    var chipHeight: CGFloat { topBarHeight - 4 }
    var candidateMinWidth: CGFloat { 54 }
    var compositionMaxWidth: CGFloat { 132 }
    var cornerRadius: CGFloat { 10 }
    var swipeThreshold: CGFloat { 26 }
    var gridColumns: Int { 8 }
    /// 键盘高即用户设置的基础高（滑杆 258–386）。
    func effectiveHeight(base: Double) -> Double {
        min(max(base, 258), 386)
    }
}

/// 液态玻璃表面（焦点控件）：iOS 26 原生 glassEffect，
/// 低版本毛玻璃+镜面描边兜底，降低透明度时实色。
/// interactive 恒关，命中区仍由 Button/contentShape 决定。
private struct KBGlassModifier<S: Shape>: ViewModifier {
    var shape: S
    var tint: Color?
    var clear: Bool = false
    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(shape.fill(tint ?? KBColor.keyWhite))
                .overlay(shape.stroke(KBColor.border,
                                      lineWidth: 1))
        } else if false {
            // 键盘扩展内存上限极低：原生 glassEffect
            // 多处叠加会让打字被系统杀掉。改轻量
            // 毛玻璃拟真，视觉接近、内存大降。
            content
        } else {
            content.background(
                shape.fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.72))
                    .overlay(shape.fill(
                        tint?.opacity(0.62)
                            ?? (colorScheme == .dark
                                ? Color.white.opacity(0.10)
                                : Color.white.opacity(0.45))))
                    .overlay(shape.stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.85),
                                     KBColor.border.opacity(0.45),
                                     KBColor.border.opacity(0.8)],
                            startPoint: .top,
                            endPoint: .bottom),
                        lineWidth: 1))
                    )
        }
    }
}

/// 键帽拟真玻璃：上亮下透的渐变 + 顶部镜面高光描边，
/// 键界与字对比不输实色键（保键界与字对比）。
private struct KBKeySurface<S: Shape>: ViewModifier {
    var shape: S
    var fill: Color
    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .background(shape.fill(LinearGradient(
                colors: [fill,
                         fill.opacity(reduceTransparency
                             ? 1 : 0.86)],
                startPoint: .top, endPoint: .bottom)))
            .overlay(shape.stroke(
                LinearGradient(
                    colors: [.white.opacity(0.55),
                             KBColor.border.opacity(0.5),
                             KBColor.border],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 1))

    }
}

/// 候选/联想 chip 表面：前几个原生玻璃（焦点区），
/// 其余拟真玻璃——横滑长列表不堆几十个玻璃效果。
private struct KBChipSurface: ViewModifier {
    var glass: Bool
    var tint: Color?
    var radius: CGFloat = 10
    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius,
                                     style: .continuous)
        if glass {
            content.kbGlass(shape, tint: tint)
        } else {
            content.kbKeySurface(shape,
                                 fill: tint ?? KBColor.keyWhite)
        }
    }
}

extension View {
    func kbGlass<S: Shape>(_ shape: S, tint: Color? = nil,
                           clear: Bool = false) -> some View {
        modifier(KBGlassModifier(shape: shape, tint: tint,
                                 clear: clear))
    }
    func kbKeySurface<S: Shape>(_ shape: S,
                                fill: Color) -> some View {
        modifier(KBKeySurface(shape: shape, fill: fill))
    }
    /// 玻璃形变身份（同容器内同 id 互相 morph）；
    /// id 为 nil 或低版本时无操作。
    @ViewBuilder
    func kbGlassID(_ id: String?,
                   in namespace: Namespace.ID) -> some View {
        self
    }
}

/// 玻璃容器：iOS 26 内元素可融合/形变，低版本透传。
struct KBGlassContainer<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
    }
}

extension Array where Element: Hashable {
    /// 保序去重（候选/联想/固定项/快捷符号防重复）。
    var kbUnique: [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

struct KeyboardView: View {
    @ObservedObject var settings: KBSettings
    @StateObject private var voice = VoiceInput()
    var actions: KBActions

    @State private var panel: KBPanel?
    @State private var composition = ""
    @State private var t9Digits = ""
    @State private var englishWord = ""
    @State private var shifted = false
    @State private var symbolPage = 0
    @State private var emojiCategory = 0
    @State private var clipItems: [String] = []
    @State private var customPhrases: [String] = []
    /// 自定义快捷符号（左字符下滑直达，长按符号增删）。
    @State private var customSymbols: [String] = []
    /// 工具栏固定项（长按功能卡增删，默认空，
    /// 中间不堆按钮；固定后功能面板不再重复）。
    @State private var toolbarPins: [String] = []
    @State private var clipRecord = true
    /// 候选上方小字筛选：点小字按编码过滤候选。
    @State private var candidateFilter: String?
    /// T9 拼音筛选（首段音节），改数字/选词时清除。
    @State private var t9Filter: String?
    /// 键盘每次出现 +1，强制刷新回车文案等现读状态。
    @State private var refreshTick = 0
    @State private var featurePage = 0
    @State private var featureDrag: CGFloat = 0
    @State private var lastCommitted = ""
    @State private var showAssociations = false
    @State private var voiceReview: String?
    @State private var voiceOriginal = ""
    @State private var voiceUseCorrected = true
    @State private var voiceReplacements: [(String, String)] = []
    @State private var lastVoiceDiagAt = Date.distantPast
    @State private var lastHapticAt = Date.distantPast
    /// 长按空格语音：实时文字直接进输入框，
    /// 这里记已插入的 partial，更新时先删后插。
    @State private var voiceFromSpace = false
    @State private var voiceInserted = ""
    @State private var voiceCancelled = false
    /// 长按菜单改权重后 +1，强制候选重算。
    @State private var candidateTick = 0
    /// 顶栏短提示：复制、清理、工具栏等操作不再静默。
    @State private var notice: String?
    @State private var showClearLearningConfirm = false
    /// 顶栏玻璃形变命名空间（主动作 morph）。
    @Namespace private var glassNS
    /// 删词撤销（开源键盘 undo-delete 式）：顶栏短暂
    /// 给出撤销入口，防误滑删一词找不回。
    @State private var undoDeleted: String?
    /// 语音上屏防重复：完成流程进行中忽略连点。
    @State private var voiceFinishing = false
    var metrics = KBMetrics()
    private var effectiveHeight: Double {
        metrics.effectiveHeight(base: settings.height)
    }
    @State private var lastUsageDiagAt = Date.distantPast

    private var composing: Bool {
        panel == nil && (!composition.isEmpty
            || !t9Digits.isEmpty || !englishWord.isEmpty)
    }

    /// 引擎结果：候选（带 consumed）+ 切分显示 +
    /// T9 拼音筛选选项。组字串再长也有候选。
    /// 上下文（已输入文字尾部）喂引擎做预判加权；
    /// 密码框不读上下文。
    private var imeContext: String {
        guard !actions.isSecure() else { return "" }
        let before = actions.contextBefore()
        let base = before.isEmpty ? lastCommitted : before
        return String(base.suffix(12))
    }

    private var imeResult: ImeResult {
        _ = candidateTick
        let context = imeContext
        switch settings.layout {
        case .english:
            return ImeResult(candidates:
                ImeEngine.shared.englishCandidates(
                    for: englishWord, context: context))
        case .qwerty:
            return ImeEngine.shared
                .pinyinCandidates(for: composition,
                                  context: context)
        case .wubi:
            return ImeEngine.shared
                .wubiCandidates(for: composition,
                                context: context)
        case .shuangpin:
            return ImeEngine.shared
                .shuangpinCandidates(for: composition,
                                     context: context)
        case .t9:
            return ImeEngine.shared.t9Candidates(
                for: t9Digits, syllableFilter: t9Filter,
                context: context)
        }
    }

    private var candidates: [ImeCandidate] {
        imeResult.candidates
    }

    /// 展示用候选：组字串本身已在左侧切分胶囊
    /// （点它上屏原文），候选里不再重复放一条。
    private var displayCandidates: [ImeCandidate] {
        let shown = candidates.filter { $0.kind != .raw }
        let rawBase = shown.isEmpty ? candidates : shown
        // 同文候选只留首个（Rime 式去重）：不同编码
        // 撞出同一词时不占两个候选位。
        var seen = Set<String>()
        let base = rawBase.filter {
            seen.insert($0.text).inserted
        }
        guard let filter = candidateFilter else { return base }
        let filtered = base.filter {
            $0.code.hasPrefix(filter)
        }
        return filtered.isEmpty ? base : filtered
    }

    var body: some View {
        GeometryReader { geo in
            let totalW = geo.size.width
            ZStack {
                // 极光底：微渐变 + 三团静态柔光，给液态
                // 玻璃折射层次；不透明度压低，键字对比
                // 不受影响。不跑动画，省电不抢注意力。
                LinearGradient(
                    colors: [KBColor.background,
                             KBColor.keyGray.opacity(0.35)],
                    startPoint: .top,
                    endPoint: .bottom)
                auroraBlob(KBColor.accentFill.opacity(0.30),
                           size: 180)
                    .offset(x: -totalW * 0.30, y: -110)
                auroraBlob(Color(red: 0.49, green: 0.36,
                                 blue: 1).opacity(0.24),
                           size: 160)
                    .offset(x: totalW * 0.32, y: -90)
                auroraBlob(Color(red: 0, green: 0.78,
                                 blue: 0.75).opacity(0.20),
                           size: 150)
                    .offset(x: totalW * 0.18, y: 120)
                VStack(spacing: metrics.keySpacing) {
                    topBar
                    panelView
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                        .transition(.opacity.combined(
                            with: .move(edge: .bottom)))
                        .id(panelID)
                }
                .animation(.spring(response: 0.32,
                                   dampingFraction: 0.86),
                           value: panelID)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(width: totalW,
                       height: CGFloat(effectiveHeight))
                // 语音采集隐藏 WebView：挂在层级里
                // getUserMedia 才可能工作，2×2 近透明、
                // 不接点击。
                if voice.isListening && voiceFromSpace {
                    voiceFullOverlay
                        .transition(.opacity)
                }
                if let captureView = voice.webView {
                    VoiceWebView(webView: captureView)
                        .frame(width: 2, height: 2)
                        .opacity(0.01)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: totalW,
                   height: CGFloat(effectiveHeight))
        }
        .frame(height: CGFloat(effectiveHeight))
        .onAppear {
            loadCustomPhrases()
            loadCustomSymbols()
            toolbarPins = (KBSettings.sharedDefaults()
                .stringArray(forKey: "yang-kb-toolbar")
                ?? []).kbUnique
            clipRecord = KBSettings.sharedDefaults()
                .object(forKey: "yang-kb-clip-record") as? Bool
                ?? true
            consumePendingVoice()
            // 首帧同步键盘高度到控制器约束。
            actions.setHeight(effectiveHeight)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .yangKeyboardWillAppear)) { _ in
            refreshTick += 1
            markKeyboardUsed()
            consumePendingVoice()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .yangKeyboardTextDidChange)) { _ in
            // 输入框切换或 returnKeyType 改变时刷新回车键文案，
            // 不重建视图，也不清空尚未上屏的组字。
            refreshTick += 1
        }
        .onChange(of: t9Digits) { _ in
            candidateFilter = nil
        }
        .onChange(of: composing) { isComposing in
            if !isComposing, panel == .candidates {
                panel = nil
            }
        }
        .onChange(of: composition) { _ in
            candidateFilter = nil
            if candidates.contains(where: {
                $0.kind == .correction }) {
                KBDiag.bump("correctionShown")
            }
            if !composition.isEmpty {
                showAssociations = false
            }
        }
        .onChange(of: voice.transcript) { text in
            if voiceFromSpace && voice.isListening
                && !voiceCancelled {
                syncVoicePartial(text)
            }
            let now = Date()
            if !text.isEmpty,
               now.timeIntervalSince(lastVoiceDiagAt) > 0.6 {
                lastVoiceDiagAt = now
                KBDiag.bump("voicePartial")
            }
        }
        .onDisappear {
            // 键盘被切走时撤销尚未完成的实时语音，避免残字
            // 留在输入框，也避免识别在后台继续运行。
            if voiceFromSpace {
                cancelVoiceFromSpace()
            } else {
                voice.cancel()
            }
        }
        .confirmationDialog(
            "清空个人学习数据？",
            isPresented: $showClearLearningConfirm,
            titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                ImeEngine.shared.clearLearning()
                candidateTick += 1
                showNotice("个人学习数据已清空")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清除个人词频、上下文学习和删词记录；置顶、自定义短语与内置词库保留。")
        }
    }

    private func auroraBlob(_ color: Color,
                            size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(
                colors: [color, color.opacity(0)],
                center: .center, startRadius: 0,
                endRadius: size / 2))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
    }

    private var panelID: String {
        switch panel {
        case .none: return "keys-\(settings.layout.rawValue)"
        case .feature: return "feature"
        case .emoji: return "emoji"
        case .clipboard: return "clipboard"
        case .phrases: return "phrases"
        case .voice: return "voice"
        case .settings: return "settings"
        case .keyboardSelect: return "keyboardSelect"
        case .numbers: return "numbers"
        case .candidates: return "candidates"
        case .textTools: return "textTools"
        }
    }

    /// 顶栏同高 morph（44）：组字时候选栏、录音时
    /// 语音条、平时工具栏，互相淡入滑动不跳版。
    private var topBar: some View {
        // 玻璃容器包住顶栏各形态：主动作（点击说话 →
        // 候选首选 → 语音上屏）同 id 液态形变衔接。
        KBGlassContainer(spacing: metrics.keySpacing + 4) {
        ZStack {
            if let notice {
                noticeBar(notice)
                    .transition(.opacity.combined(with: .offset(y: -4)))
            } else if let undoDeleted {
                undoBar(undoDeleted)
                    .transition(.opacity.combined(
                        with: .offset(y: -4)))
            } else if voice.isListening {
                listeningBar
                    .transition(.opacity.combined(
                        with: .offset(y: 6)))
            } else if composing || panel == .candidates {
                // 组字优先。9键候选不在顶栏（太挤找不到词），
                // 改到左侧竖排替换标点列；顶栏只留拼音切分
                // 与音节筛选。26键等仍用横排候选栏。
                Group {
                    if settings.layout == .t9 {
                        t9CompositionBar
                    } else {
                        candidateBar
                    }
                }
                .transition(.opacity.combined(
                    with: .offset(y: 6)))
            } else if showAssociations, panel == nil,
                      !associations.isEmpty {
                associationBar
                    .transition(.opacity.combined(
                        with: .offset(y: 6)))
            } else {
                toolbar
                    .transition(.opacity.combined(
                        with: .offset(y: -6)))
            }
        }
        .frame(height: metrics.topBarHeight)
        .animation(.spring(response: 0.3,
                           dampingFraction: 0.85),
                   value: voice.isListening)
        .animation(.spring(response: 0.3,
                           dampingFraction: 0.85),
                   value: composing)
        .animation(.spring(response: 0.3,
                           dampingFraction: 0.85),
                   value: panel == .candidates)
        .animation(YangMotion.quick, value: notice)
        .animation(YangMotion.quick, value: undoDeleted)
        }
    }

    /// 删词撤销条：4 秒内可一键恢复（防误滑删词）。
    private func undoBar(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: metrics.grayFont,
                              weight: .semibold))
                .foregroundStyle(KBColor.accent)
            Text("已删「\(text)」")
                .font(.system(size: metrics.grayFont,
                              weight: .medium))
                .foregroundStyle(KBColor.text)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button("撤销") {
                haptic()
                actions.insert(text)
                undoDeleted = nil
            }
            .font(.system(size: metrics.grayFont,
                          weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(height: metrics.chipHeight)
            .kbGlass(Capsule(),
                     tint: KBColor.accentFill.opacity(0.88))
            .contentShape(Capsule())
            .buttonStyle(KBKeyButtonStyle())
            circleButton(symbol: "xmark", label: "忽略") {
                undoDeleted = nil
            }
        }
        .padding(.horizontal, 8)
        .frame(height: metrics.topBarHeight)
    }

    private func showUndoDeleted(_ text: String) {
        guard !text.isEmpty else { return }
        undoDeleted = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if undoDeleted == text { undoDeleted = nil }
        }
    }

    private func noticeBar(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: metrics.grayFont + 2))
                .foregroundStyle(KBColor.accent)
            Text(text)
                .font(.system(size: metrics.grayFont,
                              weight: .semibold))
                .foregroundStyle(KBColor.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: metrics.topBarHeight)
        .kbGlass(RoundedRectangle(cornerRadius: 14,
                                  style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func showNotice(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if notice == text { notice = nil }
        }
    }

    /// 普通打字也记录真实使用，主 App 不再只靠语音、
    /// 联想等低频事件猜测键盘是否启用。每 5 秒最多写一次。
    private func markKeyboardUsed() {
        let now = Date()
        guard now.timeIntervalSince(lastUsageDiagAt) > 5 else { return }
        lastUsageDiagAt = now
        KBDiag.bump("keyboardUsed")
        if actions.hasFullAccess { KBDiag.bump("fullAccessSeen") }
    }

    /// 主 App 语音兜底的 pending 文本：键盘出现时
    /// 自动插入并清除（控制器侧查完全访问）。
    private func consumePendingVoice() {
        if let text = actions.consumePendingVoice(),
           !text.isEmpty {
            actions.insert(text)
            haptic()
        }
    }

    // MARK: - 工具栏（白色圆形图标，默认少数）

    private var toolbar: some View {
        // 参考豆包输入法的简洁顶栏：左侧工具，中间固定的
        //「点击说话」，右侧收起。自定义固定项可横向滑动，
        // 不把默认界面塞满图标。
        HStack(spacing: metrics.keySpacing + 2) {
            Button {
                if panel != nil {
                    closePanel()
                } else {
                    panel = .feature
                }
                haptic()
            } label: {
                Image(systemName: panel == nil
                      ? "square.grid.2x2" : "keyboard")
                    .font(.system(size: metrics.toolbarButton * 0.46,
                                  weight: .semibold))
                    .foregroundStyle(panel == nil
                                     ? KBColor.text : KBColor.accent)
                    .frame(width: metrics.toolbarButton,
                           height: metrics.toolbarButton)
                    .kbGlass(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(KBKeyButtonStyle())
            .accessibilityLabel(panel != nil ? "返回键盘" : "打开工具面板")
            if !toolbarPins.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(toolbarPins, id: \.self) { id in
                            if let item = Self.featureItems
                                .first(where: { $0.2 == id }) {
                                circleButton(symbol: item.0,
                                             label: item.1) {
                                    runFeature(id)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 160)
            }
            Spacer(minLength: 0)
            Button {
                openPanel(.voice)
                haptic()
            } label: {
                // 语音入口：蓝色液态玻璃胶囊，
                // 与候选首选同 id 形变。
                Label("点击说话", systemImage: "mic.fill")
                    .font(.system(size: metrics.grayFont,
                                  weight: .bold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 22)
                    .frame(height: metrics.chipHeight)
                    .kbGlass(Capsule(style: .continuous),
                             tint: KBColor.accentFill
                                 .opacity(0.88))
                    .kbGlassID("primary", in: glassNS)
                    .contentShape(Capsule())
            }
            .buttonStyle(KBKeyButtonStyle())
            .accessibilityLabel("点击说话")
            Spacer(minLength: 0)
            if actions.needsSwitchKey {
                weakCircleButton(symbol: "globe",
                                 label: "切换键盘") {
                    actions.nextKeyboard()
                }
            }
            weakCircleButton(symbol: "chevron.down",
                             label: panel == nil
                                 ? "收起键盘" : "返回键盘") {
                if panel != nil {
                    closePanel()
                } else {
                    actions.dismissKeyboard()
                }
            }
        }
        .frame(height: metrics.topBarHeight)
    }

    /// 功能全集（面板与工具栏共用一份，不重复定义）。
    /// 去主页/远程/网盘/荣耀/记账跳转、去手写。
    static let featureItems: [(String, String, String)] = [
        ("mic.fill", "语音", "voice"),
        ("face.smiling", "表情", "emoji"),
        ("doc.on.clipboard", "剪贴板", "clipboard"),
        ("text.bubble", "常用语", "phrases"),
        ("wand.and.stars", "润色", "textTools"),
        ("keyboard", "键盘", "keyboardSelect"),
        ("slider.horizontal.3", "设置", "settings"),
        ("doc.text", "复制诊断", "diag"),
        ("trash", "清空学习", "clearLearn"),
    ]

    /// 长按功能卡：固定到工具栏 / 取消固定。
    private func toggleToolbarPin(_ id: String) {
        haptic()
        if let i = toolbarPins.firstIndex(of: id) {
            toolbarPins.remove(at: i)
            showNotice("已从工具栏移除")
        } else if toolbarPins.count < 4 {
            toolbarPins.append(id)
            showNotice("已固定到工具栏")
        } else {
            showNotice("工具栏最多固定 4 项，请先移除一项")
        }
        KBSettings.sharedDefaults().set(
            toolbarPins, forKey: "yang-kb-toolbar")
    }

    private func circleButton(symbol: String, label: String,
                              active: Bool = false,
                              action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: metrics.toolbarButton * 0.44,
                              weight: .semibold))
                .foregroundStyle(active ? Color.white
                                 : KBColor.text)
                .frame(width: metrics.toolbarButton,
                       height: metrics.toolbarButton)
                .kbGlass(Circle(),
                         tint: active
                             ? KBColor.accentFill.opacity(0.88)
                             : nil)
                .contentShape(Circle())
        }
        .buttonStyle(KBKeyButtonStyle())
        .accessibilityLabel(label)
    }

    /// 系统键（地球/收起）：与工具钮同尺寸白圆
    /// 描边，命中区 ≥44。
    private func weakCircleButton(symbol: String, label: String,
                                  action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: metrics.toolbarButton * 0.44,
                              weight: .semibold))
                .foregroundStyle(KBColor.text)
                .frame(width: metrics.toolbarButton,
                       height: metrics.toolbarButton)
                .kbGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(KBKeyButtonStyle())
        .accessibilityLabel(label)
    }

    private func togglePanel(_ target: KBPanel) {
        if panel == .voice && target != .voice { voice.cancel() }
        panel = panel == target ? nil : target
    }

    private func closePanel() {
        if panel == .voice { voice.cancel() }
        // 语音草稿不随关面板丢弃：留在大字面板，
        // 由上屏/重说/放弃明确处理。
        panel = nil
    }

    private func openPanel(_ target: KBPanel) {
        if panel == .voice && target != .voice { voice.cancel() }
        panel = target
        if target == .clipboard { loadClipboard() }
    }

    private var associations: [String] {
        guard !actions.isSecure() else { return [] }
        let context = lastCommitted.isEmpty
            ? actions.contextBefore() : lastCommitted
        return ImeEngine.shared
            .nextWordAssociations(context: context).kbUnique
    }

    /// 无组字时上下文联想：点词上屏并继续联想。
    private var associationBar: some View {
        HStack(spacing: 5) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 5) {
                    ForEach(Array(associations.enumerated()),
                            id: \.element) { entry in
                        let word = entry.element
                        Button {
                            haptic()
                            KBDiag.bump("associationTap")
                            actions.insert(word)
                            if !lastCommitted.isEmpty {
                                ImeEngine.shared.learnContext(
                                    prev: lastCommitted,
                                    text: word)
                            }
                            lastCommitted = word
                            if associations.isEmpty {
                                showAssociations = false
                            }
                        } label: {
                            Text(word)
                                .font(.system(
                                    size: metrics.candidateFont,
                                    weight: .medium))
                                .foregroundStyle(KBColor.text)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .frame(minWidth:
                                    metrics.candidateMinWidth)
                                .frame(height: metrics.chipHeight)
                                .modifier(KBChipSurface(
                                    glass: entry.offset == 0))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(KBKeyButtonStyle())
                    }
                }
                .padding(.vertical, 2)
            }
            circleButton(symbol: "xmark", label: "关闭联想") {
                showAssociations = false
            }
        }
        .frame(height: metrics.topBarHeight)
    }

    // MARK: - 候选栏 / 语音条

    private var candidateBar: some View {
        let result = imeResult
        return HStack(spacing: 6) {
            // 组字串切分显示（ni'hao'ma / T9 拼音切分），
            // 点它上屏组字串本身。
            Button {
                haptic()
                if settings.layout == .english {
                    englishWord = ""
                    actions.insert(" ")
                } else if let raw = result.candidates
                    .last(where: { $0.kind == .raw }) {
                    pickCandidate(raw)
                }
            } label: {
                Text(settings.layout == .english
                     ? englishWord
                     : result.segmented.isEmpty
                         ? (settings.layout == .t9
                            ? t9Digits : composition)
                         : result.segmented)
                    .font(.system(size: metrics.grayFont,
                                  weight: .bold))
                    .foregroundStyle(KBColor.accent)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .minimumScaleFactor(0.8)
                    // 长句组字不能挤掉候选和展开按钮；
                    .frame(maxWidth: metrics.compositionMaxWidth)
                    .padding(.horizontal, 10)
                    .frame(height: metrics.chipHeight)
                    .kbGlass(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(KBKeyButtonStyle())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 5) {
                    // T9 拼音筛选 chips（首段音节）。
                    if settings.layout == .t9,
                       result.syllableOptions.count > 1 {
                        ForEach(result.syllableOptions,
                                id: \.self) { option in
                            Button {
                                haptic()
                                t9Filter =
                                    t9Filter == option
                                    ? nil : option
                            } label: {
                                Text(option)
                                    .font(.system(
                                        size: metrics.grayFont - 1,
                                        weight: .bold))
                                    .foregroundStyle(
                                        t9Filter == option
                                        ? Color.white
                                        : KBColor.text)
                                    .padding(.horizontal, 14)
                                    .frame(height: metrics.chipHeight)
                                    .kbGlass(Capsule(),
                                        tint: t9Filter == option
                                            ? KBColor.accentFill
                                                .opacity(0.88)
                                            : KBColor.keyGray
                                                .opacity(0.55))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(KBKeyButtonStyle())
                        }
                        Divider().frame(height: 30)
                    }
                    ForEach(Array(displayCandidates
                        .enumerated()), id: \.element.id) {
                        item in
                        candidateChip(item.element,
                                      first: item.offset == 0,
                                      glass: item.offset == 0)
                    }
                }
                .padding(.vertical, 2)

            }
            // 展开候选网格 / 收回（大圆钮，不再弱化隐藏）。
            circleButton(
                symbol: panel == .candidates
                    ? "chevron.up" : "chevron.down",
                label: panel == .candidates
                    ? "收回候选" : "展开全部候选") {
                togglePanel(.candidates)
            }
        }
        .frame(height: metrics.topBarHeight)
    }

    /// 9键顶栏：只显示拼音切分 + 音节筛选 + 展开，
    /// 候选词全部在左侧竖排列（替换标点列）。
    private var t9CompositionBar: some View {
        let result = imeResult
        return HStack(spacing: 6) {
            Button {
                haptic()
                if let raw = result.candidates
                    .last(where: { $0.kind == .raw }) {
                    pickCandidate(raw)
                }
            } label: {
                Text(result.segmented.isEmpty
                     ? t9Digits : result.segmented)
                    .font(.system(size: metrics.grayFont + 1,
                                  weight: .bold))
                    .foregroundStyle(KBColor.accent)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: 150)
                    .padding(.horizontal, 12)
                    .frame(height: metrics.chipHeight)
                    .kbGlass(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(KBKeyButtonStyle())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 5) {
                    ForEach(result.syllableOptions,
                            id: \.self) { option in
                        Button {
                            haptic()
                            t9Filter =
                                t9Filter == option
                                ? nil : option
                        } label: {
                            Text(option)
                                .font(.system(
                                    size: metrics.grayFont,
                                    weight: .bold))
                                .foregroundStyle(
                                    t9Filter == option
                                    ? Color.white
                                    : KBColor.text)
                                .padding(.horizontal, 16)
                                .frame(height: metrics.chipHeight)
                                .kbGlass(Capsule(),
                                    tint: t9Filter == option
                                        ? KBColor.accentFill
                                            .opacity(0.88)
                                        : KBColor.keyGray
                                            .opacity(0.55))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(KBKeyButtonStyle())
                    }
                }
                .padding(.vertical, 2)
            }
            circleButton(
                symbol: panel == .candidates
                    ? "chevron.up" : "chevron.down",
                label: panel == .candidates
                    ? "收回候选" : "展开全部候选") {
                togglePanel(.candidates)
            }
        }
        .frame(height: metrics.topBarHeight)
    }

    /// 9键左侧竖排候选列：打字时自动替换标点列。
    /// 大字、首选高亮、上下滑找词，点词上屏；
    /// 选完一段剩余组字继续在此出候选。
    private var t9CandidateColumn: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: metrics.keySpacing + 2) {
                ForEach(Array(displayCandidates
                    .prefix(24).enumerated()),
                        id: \.element.id) { item in
                    Button {
                        pickCandidate(item.element)
                    } label: {
                        Text(item.element.text)
                            .font(.system(
                                size: metrics.candidateFont + 1,
                                weight: item.offset == 0
                                    ? .bold : .medium))
                            .foregroundStyle(
                                item.offset == 0
                                ? Color.white : KBColor.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .modifier(KBChipSurface(
                                glass: item.offset == 0,
                                tint: item.offset == 0
                                    ? KBColor.accentFill
                                        .opacity(0.92)
                                    : KBColor.keyWhite))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KBKeyButtonStyle())
                    .contextMenu {
                        candidateMenu(item.element)
                    }
                }
                if displayCandidates.isEmpty {
                    Text("无候选")
                        .font(.system(
                            size: metrics.grayFont,
                            weight: .medium))
                        .foregroundStyle(KBColor.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
            }
        }
    }

    private func candidateChip(_ cand: ImeCandidate,
                               first: Bool,
                               glass: Bool = true) -> some View {
        // 首选实色蓝底白字（空格将选它，余光可确认），
        // 其余白底描边大目标；长按菜单不变。
        Button {
            pickCandidate(cand)
        } label: {
            HStack(spacing: 4) {
                Text(cand.text)
                if cand.kind == .custom {
                    Text("短")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(first
                            ? Color.white.opacity(0.9)
                            : KBColor.accent)
                } else if cand.kind == .correction {
                    Text("改")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(first
                            ? Color.white.opacity(0.9)
                            : KBColor.accent)
                }
            }
            .font(.system(size: metrics.candidateFont,
                          weight: first ? .bold : .medium))
            .foregroundStyle(first ? Color.white : KBColor.text)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minWidth: metrics.candidateMinWidth)
            .frame(height: metrics.chipHeight)
            .modifier(KBChipSurface(
                glass: glass,
                tint: first ? KBColor.accentFill
                    .opacity(0.88) : nil))
            .kbGlassID(first ? "primary" : nil, in: glassNS)
            .contentShape(Rectangle())
        }
        .buttonStyle(KBKeyButtonStyle())
        .contextMenu { candidateMenu(cand) }
        .transition(.opacity)
    }

    /// 长按候选菜单：固定置顶 / 删除该词 /
    /// 加自定义短语 / 复制。改完候选立即重排。
    @ViewBuilder
    private func candidateMenu(_ cand: ImeCandidate)
        -> some View {
        let pinned = ImeEngine.shared.isPinned(
            code: cand.code, text: cand.text)
        Button {
            ImeEngine.shared.setPinned(
                !pinned, code: cand.code, text: cand.text)
            candidateTick += 1
            haptic()
            showNotice(pinned ? "已取消置顶" : "已固定到候选首位")
        } label: {
            Label(pinned ? "取消置顶" : "固定置顶",
                  systemImage: pinned ? "pin.slash" : "pin")
        }
        Button {
            ImeEngine.shared.addCustomPhrase(
                code: cand.code, text: cand.text)
            addPhrase(cand.text)
            candidateTick += 1
            haptic()
            showNotice("已加入自定义短语")
        } label: {
            Label("加自定义短语", systemImage: "text.badge.plus")
        }
        Button {
            UIPasteboard.general.string = cand.text
            haptic()
            showNotice("候选已复制")
        } label: {
            Label(actions.hasFullAccess ? "复制" : "复制（需完全访问）",
                  systemImage: "doc.on.doc")
        }
        .disabled(!actions.hasFullAccess)
        Button(role: .destructive) {
            ImeEngine.shared.demote(
                code: cand.code, text: cand.text)
            candidateTick += 1
            haptic()
            showNotice("已隐藏该候选，重新选择可恢复")
        } label: {
            Label("删除该词", systemImage: "trash")
        }
    }

    /// 候选网格面板：全部候选平铺，选一段后剩余
    /// 组字继续出候选并留在网格里，选完自动收回。
    private var candidateGridPanel: some View {
        VStack(spacing: 6) {
            panelHeader("全部候选")
            ScrollView(showsIndicators: false) {
                LazyVGrid(
                    columns: [GridItem(
                        .adaptive(minimum: 84),
                        spacing: metrics.keySpacing)],
                    spacing: metrics.keySpacing) {
                    ForEach(Array(displayCandidates
                        .enumerated()),
                            id: \.element.id) { item in
                        Button {
                            pickCandidate(item.element)
                        } label: {
                            Text(item.element.text)
                                .font(.system(
                                    size: metrics.candidateFont,
                                    weight: item.offset == 0
                                        ? .bold : .medium))
                                .foregroundStyle(
                                    item.offset == 0
                                    ? Color.white : KBColor.text)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .frame(height:
                                    metrics.bottomHeight + 2)
                                .modifier(KBChipSurface(
                                    glass: item.offset == 0,
                                    tint: item.offset == 0
                                        ? KBColor.accentFill
                                            .opacity(0.88)
                                        : nil))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(KBKeyButtonStyle())
                        .contextMenu {
                            candidateMenu(item.element)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// 长按空格/语音面板录音时顶栏 morph 成语音条：
    /// 波形 + 实时文字 + 停止上屏（松手也会上屏）。
    private var listeningBar: some View {
        HStack(spacing: 9) {
            Circle().fill(Color.red)
                .frame(width: 9, height: 9)
                .scaleEffect(1 + voice.level * 0.7)
                .animation(.easeOut(duration: 0.08),
                           value: voice.level)
            waveformBars(height: 32)
            Text(voiceDisplayText.isEmpty
                 ? (voice.state == .starting
                    ? "启动中…" : "正在听…")
                 : voiceDisplayText)
                .font(.system(size: metrics.candidateFont,
                              weight: .semibold))
                .foregroundStyle(KBColor.text)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("上屏") { finishVoiceInsert() }
                .font(.system(size: metrics.grayFont,
                              weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: metrics.chipHeight)
                .kbGlass(Capsule(),
                         tint: KBColor.accentFill.opacity(0.88))
                .kbGlassID("primary", in: glassNS)
                .buttonStyle(KBKeyButtonStyle())
        }
        .padding(.horizontal, 14)
        .frame(height: metrics.topBarHeight)
        .kbGlass(RoundedRectangle(cornerRadius: 14,
                                  style: .continuous))
    }

    private func waveformBars(height: CGFloat) -> some View {
        HStack(spacing: 2.5) {
            ForEach(Array(voice.levels.suffix(14).enumerated()),
                    id: \.offset) { item in
                Capsule()
                    .fill(LinearGradient(
                        colors: [KBColor.accent,
                                 Color(red: 0.49, green: 0.36,
                                       blue: 1)],
                        startPoint: .bottom,
                        endPoint: .top))
                    .frame(width: 3,
                           height: max(3, item.element * height))
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.08),
                   value: voice.levels)
    }

    /// 选候选：只消耗 consumed 段，剩余组字保留
    /// 继续出候选；同时学习调频。
    private func pickCandidate(_ cand: ImeCandidate) {
        undoDeleted = nil
        haptic()
        if cand.kind == .correction {
            KBDiag.bump("correctionPicked")
        }
        let secure = actions.isSecure()
        switch settings.layout {
        case .english:
            for _ in englishWord { actions.deleteBackward() }
            actions.insert(cand.text + " ")
            englishWord = ""
        case .qwerty, .wubi, .shuangpin:
            actions.insert(cand.text)
            if !secure {
                ImeEngine.shared.learn(code: cand.code,
                                       text: cand.text)
            }
            composition = String(
                composition.dropFirst(
                    min(cand.consumed, composition.count)))
        case .t9:
            actions.insert(cand.text)
            if !secure {
                ImeEngine.shared.learn(code: cand.code,
                                       text: cand.text)
            }
            t9Digits = String(
                t9Digits.dropFirst(
                    min(cand.consumed, t9Digits.count)))
            t9Filter = nil
        }
        if settings.layout != .english {
            if secure {
                // 密码框不记录、不联想。
                lastCommitted = ""
                showAssociations = false
            } else {
                if !lastCommitted.isEmpty,
                   composition.isEmpty, t9Digits.isEmpty {
                    ImeEngine.shared.learnContext(
                        prev: lastCommitted, text: cand.text)
                }
                lastCommitted = cand.text
                // 还有剩余组字时继续出候选，不切联想。
                showAssociations = composition.isEmpty
                    && t9Digits.isEmpty
            }
        }
        // 候选网格里选完最后一段自动收回键盘。
        if panel == .candidates, !composing {
            panel = nil
        }
    }

    private func haptic() {
        markKeyboardUsed()
        guard actions.hasFullAccess,
              settings.hapticLevel > 0 else { return }
        // 连删等高频调用节流，避免震动叠成一片。
        let now = Date()
        guard now.timeIntervalSince(lastHapticAt) > 0.045
        else { return }
        lastHapticAt = now
        let style: UIImpactFeedbackGenerator.FeedbackStyle =
            settings.hapticLevel >= 3 ? .heavy
            : settings.hapticLevel == 2 ? .medium : .light
        UIImpactFeedbackGenerator(style: style)
            .impactOccurred()
    }

    /// 删除键下滑：删一词（到上一个标点/空格为止，
    /// 最多 12 字）；组字中先清组字。
    private func deleteLastWord() {
        haptic()
        if !composition.isEmpty || !t9Digits.isEmpty
            || !englishWord.isEmpty {
            clearComposition()
            return
        }
        let before = actions.contextBefore()
        guard !before.isEmpty else { return }
        var count = 0
        for ch in before.reversed() {
            if count >= 12 { break }
            if count > 0,
               "，。？！、；：,.?!;: \n".contains(ch) {
                break
            }
            count += 1
        }
        let deleted = String(before.suffix(max(count, 1)))
        for _ in 0..<max(count, 1) {
            actions.deleteBackward()
        }
        lastCommitted = ""
        showUndoDeleted(deleted)
    }

    private func clearComposition() {
        composition = ""
        t9Digits = ""
        englishWord = ""
        t9Filter = nil
        candidateFilter = nil
        showAssociations = false
    }

    /// 组字未上屏时先上屏整句首选（标点/换行前调用）。
    private func commitFirstCandidate() {
        if settings.layout != .english,
           settings.layout != .t9, !composition.isEmpty {
            if let first = candidates.first {
                pickCandidate(first)
                // 首选只消耗一段时，剩余继续上屏首选，
                // 直到组字清空（长句标点前整句上屏）。
                while !composition.isEmpty,
                      let next = candidates.first {
                    pickCandidate(next)
                }
            } else {
                actions.insert(composition)
                composition = ""
            }
        } else if settings.layout == .t9, !t9Digits.isEmpty {
            // 首选若是数字串兜底，标点前不上屏数字。
            if let first = candidates.first,
               first.kind != .raw {
                pickCandidate(first)
                while !t9Digits.isEmpty,
                      let next = candidates.first,
                      next.kind != .raw {
                    pickCandidate(next)
                }
            }
            t9Digits = ""
            t9Filter = nil
        }
        englishWord = ""
    }

    // MARK: - 面板分发

    @ViewBuilder
    private var panelView: some View {
        if voice.isListening || voiceReview != nil {
            voiceLivePanel
        } else {
        switch panel {
        case .none:
            keyboardKeys
        case .candidates: candidateGridPanel
        case .feature: featurePanel
        case .keyboardSelect: keyboardSelectPanel
        case .numbers: numberKeys
        case .emoji: emojiPanel
        case .clipboard: clipboardPanel
        case .phrases: phrasesPanel
        case .voice: voicePanel
        case .settings: settingsPanel
        case .textTools: textToolsPanel
        }
        }
    }

    @ViewBuilder
    private var keyboardKeys: some View {
        switch settings.layout {
        case .t9: t9Keys
        case .qwerty, .wubi, .shuangpin, .english: letterKeys
        }
    }

    private func panelHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: metrics.grayFont,
                              weight: .bold))
                .foregroundStyle(KBColor.text)
            Spacer()
            Button("返回键盘") { closePanel() }
                .font(.system(size: metrics.grayFont,
                              weight: .bold))
                .foregroundStyle(KBColor.accent)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .kbGlass(Capsule())
                .contentShape(Capsule())
                .buttonStyle(KBKeyButtonStyle())
        }
        .frame(height: 48)
    }

    // MARK: - 左上展开：4×2 大卡功能面板（图1式）

    private var featurePanel: some View {
        // 固定到工具栏的项不在面板重复出现；
        // 长按卡片固定/取消。两页以内左右滑。
        // 简洁：复制诊断/清空学习是低频维护项，移设置
        // 面板；功能面板只留日常输入工具（一页放完）。
        let items = Self.featureItems.filter {
            !toolbarPins.contains($0.2)
                && $0.2 != "diag" && $0.2 != "clearLearn"
        }
        let pages: [[(String, String, String)]] = stride(
            from: 0, to: max(items.count, 1), by: 8).map {
            Array(items[$0..<min($0 + 8, items.count)])
        }
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                circleButton(symbol: "chevron.up",
                             label: "收回键盘") {
                    closePanel()
                }
                Spacer()
                if pages.count > 1 {
                    circleButton(symbol: "chevron.left",
                                 label: "上一页") {
                        setFeaturePage(0)
                    }
                    circleButton(symbol: "chevron.right",
                                 label: "下一页") {
                        setFeaturePage(1)
                    }
                }
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(pages.indices, id: \.self) { page in
                        LazyVGrid(
                            columns: Array(repeating: GridItem(
                                .flexible(), spacing: 8),
                                count: 4),
                            spacing: 8) {
                            ForEach(Array(pages[page]
                                .enumerated()),
                                    id: \.offset) { entry in
                                featureCard(entry.element.0,
                                            entry.element.1) {
                                    runFeature(entry.element.2)
                                }
                                .onLongPressGesture {
                                    toggleToolbarPin(
                                        entry.element.2)
                                }
                            }
                        }
                        .frame(width: geo.size.width)
                    }
                }
                .offset(x: -CGFloat(featurePage)
                        * geo.size.width
                        + max(-60, min(60, featureDrag)))
                .animation(.spring(response: 0.32,
                                   dampingFraction: 0.86),
                           value: featurePage)
            }
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { value in
                        if abs(value.translation.width)
                            > abs(value.translation.height) {
                            featureDrag = value.translation.width
                        }
                    }
                    .onEnded { value in
                        featureDrag = 0
                        if value.translation.width < -40 {
                            setFeaturePage(1)
                        } else if value.translation.width > 40 {
                            setFeaturePage(0)
                        }
                    })
            if pages.count > 1 {
                HStack(spacing: 8) {
                    ForEach(pages.indices, id: \.self) { page in
                        Button {
                            setFeaturePage(page)
                        } label: {
                            Circle()
                                .fill(featurePage == page
                                      ? KBColor.accentFill
                                      : KBColor.keyGray)
                                .frame(width: 10, height: 10)
                                .frame(width: 44, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("第\(page + 1)页")
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func setFeaturePage(_ page: Int) {
        let target = max(0, min(1, page))
        if target != featurePage {
            featurePage = target
            KBDiag.bump("panelPage")
            haptic()
        }
    }

    private func runFeature(_ id: String) {
        switch id {
        case "voice": openPanel(.voice)
        case "emoji": openPanel(.emoji)
        case "clipboard":
            openPanel(.clipboard)
            loadClipboard()
        case "keyboardSelect": openPanel(.keyboardSelect)
        case "phrases": openPanel(.phrases)
        case "textTools": openPanel(.textTools)
        case "settings": openPanel(.settings)
        case "diag":
            if actions.hasFullAccess {
                UIPasteboard.general.string =
                    "YANG键盘诊断\n" + KBDiag.summary()
                showNotice("诊断信息已复制")
            } else {
                showNotice("复制诊断需要开启完全访问")
            }
            haptic()
        case "clearLearn":
            showClearLearningConfirm = true
        default: break
        }
    }

    private func featureCard(_ symbol: String, _ label: String,
                             action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 25,
                                  weight: .semibold))
                    .foregroundStyle(KBColor.text)
                Text(label)
                    .font(.system(size: metrics.grayFont,
                                  weight: .semibold))
                    .foregroundStyle(KBColor.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            .kbGlass(RoundedRectangle(cornerRadius: 18,
                                      style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(KBKeyButtonStyle())
        .accessibilityLabel(label)
    }

    // MARK: - 键盘选择（九宫格 / 26键 / 英文，持久化）

    private var keyboardSelectPanel: some View {
        VStack(spacing: 10) {
            panelHeader("键盘选择")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(KBLayout.allCases, id: \.self) { layout in
                        Button {
                            settings.layout = layout
                            clearComposition()
                            closePanel()
                            haptic()
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: layout == .t9
                                      ? "grid" : "keyboard")
                                    .font(.system(
                                        size: 26,
                                        weight: .semibold))
                                Text(layout.label)
                                    .font(.system(
                                        size: metrics.grayFont,
                                        weight: .bold))
                                    .lineLimit(1)
                                Image(systemName:
                                    settings.layout == layout
                                    ? "checkmark.circle.fill"
                                    : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(
                                        settings.layout == layout
                                        ? KBColor.accent
                                        : KBColor.keyGray)
                            }
                            .foregroundStyle(KBColor.text)
                            .frame(width: 94,
                                   height: 106)
                            .kbGlass(RoundedRectangle(
                                cornerRadius: 18,
                                style: .continuous),
                                tint: settings.layout == layout
                                    ? KBColor.accentFill
                                        .opacity(0.28) : nil)
                            .overlay(RoundedRectangle(
                                cornerRadius: 18,
                                style: .continuous)
                                .stroke(settings.layout == layout
                                        ? KBColor.accentFill
                                        : Color.clear,
                                        lineWidth: 3))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(KBKeyButtonStyle())
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - 九宫格（默认，图2式）
    // 左列标点灰键，中间 3×3 白键（数字小字右上角），
    // 右列删除/重输/表情灰键，底行符号/123/空格/中英/换行。
    // 组字：按数字键累积数字串，候选按拼音数字编码
    // 匹配词库（PinyinLexicon.t9Candidates），点候选或
    // 空格上屏首选；重输清组合串。

    private var t9Keys: some View {
        let center: [[(String, String)]] = [
            [("@#", "1"), ("ABC", "2"), ("DEF", "3")],
            [("GHI", "4"), ("JKL", "5"), ("MNO", "6")],
            [("PQRS", "7"), ("TUV", "8"), ("WXYZ", "9")],
        ]
        let punct = ["，", "。", "？", "！"]
        return VStack(spacing: metrics.keySpacing + 2) {
            HStack(spacing: metrics.keySpacing + 2) {
                // 打字时左侧竖排标点列自动换成候选词列
                // 并加宽，词一眼能找到；没打字时恢复标点。
                if t9Digits.isEmpty {
                    VStack(spacing: metrics.keySpacing + 2) {
                        ForEach(punct, id: \.self) { p in
                            PunctKeyView(text: p,
                                         fontSize: metrics.grayFont,
                                         cornerRadius:
                                             metrics.cornerRadius,
                                         swipeThreshold:
                                             metrics.swipeThreshold,
                                         onTap: {
                                             insertPunctuation(p)
                                         },
                                         onSwipeDown: {
                                             openCustomSymbols()
                                         })
                        }
                    }
                    .frame(width: metrics.sideKeyWidth)
                } else {
                    t9CandidateColumn
                        .frame(width: 78)
                }
                VStack(spacing: metrics.keySpacing + 2) {
                    ForEach(Array(center.enumerated()),
                            id: \.offset) { item in
                        HStack(spacing: metrics.keySpacing + 2) {
                            ForEach(item.element, id: \.1) { key in
                                t9Key(label: key.0, digit: key.1)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
                VStack(spacing: metrics.keySpacing + 2) {
                    DeleteKeyView(fill: KBColor.keyGray,
                                  textColor: KBColor.text,
                                  iconSize: metrics.grayFont + 5,
                                  cornerRadius:
                                      metrics.cornerRadius,
                                  swipeThreshold:
                                      metrics.swipeThreshold,
                                  onDelete: { tapDelete() },
                                  onSwipeUp: {
                                      haptic()
                                      clearComposition()
                                  },
                                  onSwipeDown: {
                                      deleteLastWord()
                                  })
                    .frame(maxHeight: .infinity)
                    grayKey(text: "重输") {
                        haptic()
                        t9Digits = ""
                        composition = ""
                    }
                    .frame(maxHeight: .infinity)
                    grayKey(text: "、") {
                        insertPunctuation("、")
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(width: metrics.t9SideWidth)
            }
            .frame(maxHeight: .infinity)
            bottomRow
        }
    }

    private func t9Key(label: String, digit: String)
        -> some View {
        T9KeyView(
            label: label, digit: digit,
            fill: KBColor.keyWhite, textColor: KBColor.text,
            secondary: KBColor.secondary,
            fontSize: metrics.t9Font,
            cornerRadius: metrics.cornerRadius,
            onTap: {
                haptic()
                if digit == "1" {
                    symbolPage = 1
                    openPanel(.numbers)
                } else if t9Digits.count < 48 {
                    t9Digits += digit
                    t9Filter = nil
                }
            },
            onLongPress: {
                // 长按九宫格直接上屏数字。
                haptic()
                commitFirstCandidate()
                actions.insert(digit)
            })
    }

    // MARK: - 26 键（拼音 / 英文）

    private var letterKeys: some View {
        VStack(spacing: metrics.keySpacing + 1) {
            keyRow(Array("qwertyuiop"))
            // 第二行内缩，贴近系统键盘布局。
            keyRow(Array("asdfghjkl"))
                .padding(.horizontal, 14)
            HStack(spacing: metrics.keySpacing) {
                if settings.layout == .english {
                    grayKey(symbol: shifted
                            ? "shift.fill" : "shift",
                            active: shifted) {
                        shifted.toggle()
                    }
                    .frame(width: metrics.sideKeyWidth)
                } else {
                    grayKey(text: "重输") {
                        haptic()
                        composition = ""
                    }
                    .frame(width: metrics.sideKeyWidth)
                }
                ForEach(Array("zxcvbnm"), id: \.self) { ch in
                    letterKey(ch)
                }
                DeleteKeyView(fill: KBColor.keyGray,
                              textColor: KBColor.text,
                              iconSize: metrics.grayFont + 5,
                              cornerRadius: metrics.cornerRadius,
                              swipeThreshold:
                                  metrics.swipeThreshold,
                              onDelete: { tapDelete() },
                              onSwipeUp: {
                                  haptic()
                                  clearComposition()
                              },
                              onSwipeDown: {
                                  deleteLastWord()
                              })
                .frame(width: metrics.sideKeyWidth + 10)
            }
            .frame(maxHeight: .infinity)
            bottomRow
        }
    }

    private func keyRow(_ letters: [Character]) -> some View {
        HStack(spacing: metrics.keySpacing) {
            ForEach(letters, id: \.self) { letterKey($0) }
        }
        .frame(maxHeight: .infinity)
    }

    /// 26 键上滑/长按符号表（顶行数字，其余常用符号）。
    private func symbolForLetter(_ ch: Character) -> String {
        switch ch {
        case "q": return "1"
        case "w": return "2"
        case "e": return "3"
        case "r": return "4"
        case "t": return "5"
        case "y": return "6"
        case "u": return "7"
        case "i": return "8"
        case "o": return "9"
        case "p": return "0"
        case "a": return "@"
        case "s": return "#"
        case "d": return "$"
        case "f": return "%"
        case "g": return "&"
        case "h": return "-"
        case "j": return "+"
        case "k": return "("
        case "l": return ")"
        case "z": return "*"
        case "x": return "\""
        case "c": return "'"
        case "v": return ":"
        case "b": return ";"
        case "n": return "，"
        case "m": return "。"
        default: return ""
        }
    }

    private func letterKey(_ ch: Character) -> some View {
        let label = String(ch).uppercased()
        let symbol = symbolForLetter(ch)
        return LetterKeyView(
            label: label, symbol: symbol,
            fill: KBColor.keyWhite, textColor: KBColor.text,
            accent: KBColor.accentFill,
            fontSize: metrics.letterFont,
            cornerRadius: metrics.cornerRadius,
            swipeThreshold: metrics.swipeThreshold,
            onTap: { tapLetter(ch) },
            onSymbol: {
                haptic()
                commitFirstCandidate()
                actions.insert(symbol)
            })
    }

    private func tapLetter(_ ch: Character) {
        undoDeleted = nil
        haptic()
        if settings.layout != .english {
            if composition.count < 48 {
                composition.append(ch)
            }
        } else {
            let s = shifted ? String(ch).uppercased()
                : String(ch)
            actions.insert(s)
            englishWord += String(ch)
            if shifted { shifted = false }
        }
    }

    /// 灰功能键（图2左/右列与底行两侧）。
    private func grayKey(text: String? = nil,
                         symbol: String? = nil,
                         active: Bool = false,
                         bold: Bool = false,
                         action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: metrics.grayFont + 3,
                                      weight: .semibold))
                } else {
                    Text(text ?? "")
                        .font(.system(size: metrics.grayFont,
                                      weight: bold ? .bold
                                          : .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(active ? Color.white : KBColor.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .kbKeySurface(RoundedRectangle(
                cornerRadius: metrics.cornerRadius,
                style: .continuous),
                fill: active ? KBColor.accentFill
                    : KBColor.keyGray)
            .contentShape(Rectangle())
        }
        .buttonStyle(KBKeyButtonStyle())
    }

    private func tapDelete() {
        haptic()
        if settings.layout == .t9, !t9Digits.isEmpty {
            t9Digits.removeLast()
            t9Filter = nil
        } else if settings.layout != .t9,
                  settings.layout != .english,
                  !composition.isEmpty {
            // 全拼、五笔、双拼都先删组字编码，不能误删
            // 输入框里已经上屏的正文。
            composition.removeLast()
        } else {
            actions.deleteBackward()
            lastCommitted = ""
            showAssociations = false
            if settings.layout == .english,
               !englishWord.isEmpty {
                englishWord.removeLast()
            }
        }
    }

    // MARK: - 底行：符 | 123 | 空格（正中间）| 中/英 | 换行
    // （符号在九宫格 1 键 / 数字面板 #+=，底行
    // 不再放重复的「符号」键，空格更宽。）

    private var bottomRow: some View {
        // 左右各两键等宽，空格正居中；两侧系统/功能键
        // 弱化成灰键，空格是底行唯一白键。
        HStack(spacing: metrics.keySpacing + 1) {
            PunctKeyView(text: "，",
                         fontSize: metrics.grayFont + 2,
                         cornerRadius: metrics.cornerRadius,
                         swipeThreshold: metrics.swipeThreshold,
                         onTap: {
                             insertPunctuation("，")
                         },
                         onSwipeDown: {
                             openCustomSymbols()
                         })
            .frame(width: metrics.sideKeyWidth)
            grayKey(text: "123", bold: true) {
                symbolPage = 0
                openPanel(.numbers)
            }
            .frame(width: metrics.sideKeyWidth)
            spaceKey
            grayKey(text: settings.layout == .english
                    ? "中" : "中/英", bold: true) {
                haptic()
                clearComposition()
                settings.layout = settings.layout == .english
                    ? settings.lastChineseLayout : .english
            }
            .frame(width: metrics.sideKeyWidth)
            grayKey(text: actions.returnLabel, active: true,
                    bold: true) {
                tapReturn()
            }
            // 回车/发送是底行主动作：随档加宽加高。
            .frame(width: actions.returnLabel.count > 2
                   ? metrics.returnLongWidth
                   : metrics.returnWidth)
        }
        .frame(height: metrics.bottomHeight)
    }

    /// 左字符下滑：直达自定义快捷符号页。
    private func openCustomSymbols() {
        haptic()
        symbolPage = 1
        openPanel(.numbers)
    }

    private func loadCustomSymbols() {
        let saved = KBSettings.sharedDefaults()
            .stringArray(forKey: "yang-kb-custom-symbols")
        customSymbols = (saved
            ?? ["¥", "%", "@", "#", "&", "*", "+", "="])
            .kbUnique
    }

    /// 长按符号增删自定义快捷（持久化）。
    private func toggleCustomSymbol(_ symbol: String) {
        haptic()
        if let i = customSymbols.firstIndex(of: symbol) {
            customSymbols.remove(at: i)
        } else {
            customSymbols.insert(symbol, at: 0)
            customSymbols = Array(customSymbols.prefix(16))
        }
        KBSettings.sharedDefaults().set(
            customSymbols, forKey: "yang-kb-custom-symbols")
    }

    /// 空格键：中间麦克风图标提示；短按空格/选首候选，
    /// 长按（0.45s）开始录音，松手结束并上屏。
    private var spaceKey: some View {
        SpaceKeyView(
            fill: KBColor.keyWhite,
            textColor: KBColor.text,
            listening: voice.isListening,
            fontSize: metrics.grayFont,
            cornerRadius: metrics.cornerRadius,
            cursorStep: 12,
            onTap: { tapSpace() },
            onLongPressStart: { startVoiceFromSpace() },
            onLongPressEnd: { finishVoiceFromSpace() },
            onSwipeUpCancel: { cancelVoiceFromSpace() },
            onCursorMove: { offset in
                actions.moveCursor(offset)
            })
    }

    private func tapSpace() {
        haptic()
        if settings.layout == .t9, !t9Digits.isEmpty,
           let first = candidates.first {
            pickCandidate(first)
        } else if settings.layout != .english,
                  settings.layout != .t9,
                  !composition.isEmpty,
                  let first = candidates.first {
            pickCandidate(first)
        } else {
            actions.insert(" ")
            englishWord = ""
        }
    }

    private func tapReturn() {
        haptic()
        commitFirstCandidate()
        actions.insert("\n")
        lastCommitted = ""
        showAssociations = false
    }

    private func insertPunctuation(_ s: String) {
        haptic()
        commitFirstCandidate()
        actions.insert(s)
        lastCommitted = ""
        showAssociations = false
    }

    // MARK: - 语音（长按空格 / 语音面板共用）

    /// 语音热词：常用语短句 + 最近上屏词，喂识别器。
    private var voiceHints: [String] {
        (customPhrases + [lastCommitted]).kbUnique
    }

    private func startVoiceFromSpace() {
        haptic()
        voiceReview = nil
        voiceReplacements = []
        voiceUseCorrected = true
        voiceFromSpace = true
        voiceInserted = ""
        voiceCancelled = false
        voiceFinishing = false
        voice.onSilenceTimeout = { [self] in
            finishVoiceFromSpace()
        }
        voice.start(fullAccess: actions.hasFullAccess,
                    hints: voiceHints)
        if case .denied = voice.state {
            voiceFromSpace = false
            panel = .voice
        }
    }

    /// 增量替换已上屏语音：只删改与新版不同的尾部
    /// （公共前缀不动），partial 高频更新不整段删插，
    /// 输入框不闪烁、宿主 App 不反复重排。
    private func replaceInsertedVoice(with text: String) {
        let old = Array(voiceInserted)
        let new = Array(text)
        var common = 0
        while common < min(old.count, new.count),
              old[common] == new[common] {
            common += 1
        }
        for _ in common..<old.count {
            actions.deleteBackward()
        }
        if common < new.count {
            actions.insert(String(new[common...]))
        }
        voiceInserted = text
    }

    /// 实时 partial 直接进输入框（增量同步）。
    private func syncVoicePartial(_ raw: String) {
        let text = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard text != voiceInserted else { return }
        replaceInsertedVoice(with: text)
    }

    /// 上滑撤回：停识别、删掉已实时插入的文字。
    private func cancelVoiceFromSpace() {
        guard voiceFromSpace, !voiceCancelled else { return }
        voiceCancelled = true
        haptic()
        voice.cancel()
        for _ in voiceInserted { actions.deleteBackward() }
        voiceInserted = ""
        voiceFromSpace = false
    }

    /// 松手：修正版替换实时文字，进编辑面板
    /// （可撤回/完成，不重复上屏）。
    private func finishVoiceFromSpace() {
        guard voiceFromSpace else {
            finishVoiceInsert()
            return
        }
        if voiceCancelled {
            voiceCancelled = false
            return
        }
        guard !voiceFinishing else { return }
        voiceFinishing = true
        voice.stop { [self] text in
            voiceFinishing = false
            let final = finalVoiceText(text)
            replaceInsertedVoice(with: final)
            voiceFromSpace = false
            if final.isEmpty {
                voice.showNotice(
                    "没听清，再试一次，或点下面在 YANG 里录。")
                panel = .voice
                return
            }
            lastCommitted = final
            showAssociations = true
            voiceOriginal = text
            voiceReview = final
            panel = .voice
        }
    }

    /// 全键盘语音动画：整面微渐变 + 波形 + 实时字，
    /// 不接点击，手指还在空格上。
    private var voiceFullOverlay: some View {
        ZStack {
            LinearGradient(
                colors: [KBColor.accent.opacity(0.20),
                         KBColor.background.opacity(0.88)],
                startPoint: .top,
                endPoint: .bottom)
            VStack(spacing: 12) {
                waveformBars(height: 44)
                Text(voiceDisplayText.isEmpty
                     ? "正在听…"
                     : voiceDisplayText)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(KBColor.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 24)
                HStack(spacing: 14) {
                    Label("上滑取消", systemImage: "chevron.up")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(KBColor.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .kbGlass(Capsule())
                    Label("松手完成", systemImage: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .kbGlass(Capsule(),
                                 tint: KBColor.accentFill
                                     .opacity(0.88))
                }
                .padding(.horizontal, 8)
            }
            .padding(20)
            .kbGlass(RoundedRectangle(cornerRadius: 24,
                                      style: .continuous))
            .padding(.horizontal, 16)
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.18),
                   value: voice.isListening)
    }

    /// 语音显示文本：实时 partial 经本地修正
    /// （同音/口头禅/金额/标点），可切原文。
    private var voiceDisplayText: String {
        if let review = voiceReview { return review }
        let raw = voice.transcript
        if raw.isEmpty { return "" }
        var text = voiceUseCorrected
            ? VoiceCorrector.correct(
                raw, addPunctuation: true)
            : raw
        for (from, to) in voiceReplacements {
            text = text.replacingOccurrences(
                of: from, with: to)
        }
        return text
    }

    private func finalVoiceText(_ raw: String) -> String {
        var text = voiceUseCorrected
            ? VoiceCorrector.correct(
                raw, addPunctuation: true)
            : raw.trimmingCharacters(
                in: .whitespacesAndNewlines)
        for (from, to) in voiceReplacements {
            text = text.replacingOccurrences(
                of: from, with: to)
        }
        if voiceUseCorrected, text != raw {
            KBDiag.bump("voiceCorrected")
        }
        return text
    }

    /// 松手/点上屏：默认上屏修正版。
    private func finishVoiceInsert() {
        guard !voiceFinishing else { return }
        if let review = voiceReview {
            voiceFinishing = true
            let text = review.trimmingCharacters(
                in: .whitespacesAndNewlines)
            voiceReview = nil
            // 清草稿：连点上屏不会把同一句再插一遍。
            voice.clearTranscript()
            if !text.isEmpty {
                actions.insert(text)
                lastCommitted = text
                showAssociations = true
            }
            if panel == .voice { panel = nil }
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.4) {
                voiceFinishing = false
            }
            return
        }
        voiceFinishing = true
        voice.stop { [self] text in
            voiceFinishing = false
            voice.clearTranscript()
            let final = finalVoiceText(text)
            if !final.isEmpty {
                actions.insert(final)
                lastCommitted = final
                showAssociations = true
                if panel == .voice { panel = nil }
            } else {
                // 没听清不静默：打开语音面板说人话，
                // 草稿（若有）保留可重说。
                voice.showNotice(
                    "没听清，再试一次，或点下面在 YANG 里录。")
                panel = .voice
            }
        }
    }

    /// 面板点停止：进一键修改（不直接上屏）。
    private func finishVoiceReview() {
        guard !voiceFinishing else { return }
        voiceFinishing = true
        voice.stop { [self] text in
            voiceFinishing = false
            let raw = text.trimmingCharacters(
                in: .whitespacesAndNewlines)
            if raw.isEmpty {
                voice.showNotice(
                    "没听清，再试一次，或点下面在 YANG 里录。")
                panel = .voice
                return
            }
            voiceOriginal = raw
            voiceReview = finalVoiceText(raw)
        }
    }

    /// 语音编辑面板：松手后看修正结果，
    /// 撤回/重说/完成。无长说明。
    private var voiceLivePanel: some View {
        return VStack(spacing: 10) {
            HStack(spacing: 9) {
                Circle().fill(Color.red)
                    .frame(width: 9, height: 9)
                    .opacity(voice.isListening ? 1 : 0.25)
                waveformBars(height: 24)
                Spacer()
                if voiceReview != nil {
                    Text(voiceUseCorrected ? "已修正" : "原文")
                        .font(.system(size: metrics.grayFont - 1,
                                      weight: .semibold))
                        .foregroundStyle(KBColor.secondary)
                }
            }
            ScrollView(showsIndicators: false) {
                Text(voiceDisplayText.isEmpty
                     ? (voice.state == .starting
                        ? "启动中…" : "正在听…")
                     : voiceDisplayText)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(
                        voiceDisplayText.isEmpty
                        ? KBColor.secondary : KBColor.text)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
                    .padding(16)
                    .kbGlass(RoundedRectangle(
                        cornerRadius: 18, style: .continuous))
            }
            HStack(spacing: 7) {
                // 纠错简化：默认修正，只留撤回/重说/完成。
                if voiceReview != nil {
                    voiceChip("撤回", active: false) {
                        haptic()
                        for _ in voiceInserted {
                            actions.deleteBackward()
                        }
                        voiceInserted = ""
                        voiceReview = nil
                        voiceReplacements = []
                        if panel == .voice { panel = nil }
                    }
                }
                if voiceReview != nil {
                    voiceChip(voiceUseCorrected
                              ? "原文" : "修正版",
                              active: false) {
                        haptic()
                        voiceUseCorrected.toggle()
                        let next = finalVoiceText(voiceOriginal)
                        voiceReview = next
                        // 已实时上屏的同步替换，不留旧版。
                        if !voiceInserted.isEmpty {
                            replaceInsertedVoice(with: next)
                        }
                    }
                }
                voiceChip("重说", active: false) {
                    haptic()
                    for _ in voiceInserted {
                        actions.deleteBackward()
                    }
                    voiceInserted = ""
                    voiceReview = nil
                    voiceReplacements = []
                    voice.clearTranscript()
                    voiceFinishing = false
                    // 重说必须重启识别：只清草稿的话识别器
                    // 下一帧 partial 会把旧句整段灌回来。
                    voice.cancel()
                    voice.onSilenceTimeout = { [self] in
                        finishVoiceReview()
                    }
                    voice.start(fullAccess:
                        actions.hasFullAccess,
                        hints: voiceHints)
                }
                Spacer(minLength: 2)
                if voice.isListening, panel == .voice {
                    voiceChip("改一下", active: false) {
                        finishVoiceReview()
                    }
                }
                Button(voiceInserted.isEmpty ? "上屏" : "完成") {
                    if voiceInserted.isEmpty {
                        finishVoiceInsert()
                    } else {
                        voiceInserted = ""
                        voiceReview = nil
                        panel = nil
                    }
                }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(height: 48)
                    .kbGlass(Capsule(),
                             tint: KBColor.accentFill
                                 .opacity(0.88))
                    .buttonStyle(KBKeyButtonStyle())
            }
        }
        .padding(.vertical, 2)
    }

    private func voiceChip(_ label: String, active: Bool,
                           action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: metrics.grayFont,
                              weight: .bold))
                .foregroundStyle(active ? Color.white
                                 : KBColor.text)
                .padding(.horizontal, 18)
                .frame(height: 48)
                .kbGlass(Capsule(),
                         tint: active
                             ? KBColor.accentFill.opacity(0.88)
                             : nil)
                .contentShape(Capsule())
        }
        .buttonStyle(KBKeyButtonStyle())
    }

    private func applyVoiceReplacement(_ from: String,
                                       _ to: String) {
        if let review = voiceReview,
           let range = review.range(of: from) {
            var next = review
            next.replaceSubrange(range, with: to)
            voiceReview = next
        } else {
            voiceReplacements.append((from, to))
        }
    }

// MARK: - 数字符号

private var numberKeys: some View {
let pages: [[String]] = [
["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
["-", "/", "：", "；", "（", "）", "¥", "＆", "＠", "＂"],
["。", "，", "、", "？", "！", "…", "·", "～", "《", "》"],
]
let allSymbols = ["｛", "｝", "＃", "％",
"＾", "＊", "＋", "＝", "＿", "＼", "｜",
"＜", "＞", "＄", "€", "£", "°", "℃",
"①", "②", "③", "★", "☆", "♥", "✓", "→", "←"]
return VStack(spacing: metrics.keySpacing + 1) {
if symbolPage == 0 {
ForEach(pages, id: \.self) { row in
HStack(spacing: metrics.keySpacing) {
ForEach(row, id: \.self) { s in
symbolKey(s)
}
}
.frame(maxHeight:.infinity)
}
} else {
ScrollView(showsIndicators: false) {
LazyVGrid(
columns: Array(repeating: GridItem(
.flexible(), spacing: metrics.keySpacing),
count: metrics.gridColumns),
spacing: metrics.keySpacing) {
ForEach(customSymbols + allSymbols.filter {
!customSymbols.contains($0)
}, id: \.self) { s in
symbolKey(s)
.frame(height: metrics.bottomHeight)
}
}
}
.frame(maxHeight:.infinity)
}
HStack(spacing: metrics.keySpacing + 1) {
grayKey(text: symbolPage == 0 ? "#+=" : "123",
bold: true) {
symbolPage = symbolPage == 0 ? 1 : 0
}
.frame(width: metrics.sideKeyWidth)
grayKey(text: "返回", bold: true) { closePanel()}
.frame(width: metrics.sideKeyWidth)
spaceKey
DeleteKeyView(fill: KBColor.keyGray,
textColor: KBColor.text,
iconSize: metrics.grayFont + 5,
cornerRadius: metrics.cornerRadius,
swipeThreshold: metrics.swipeThreshold,
onDelete: { tapDelete() },
onSwipeUp: { clearComposition() },
onSwipeDown: { deleteLastWord() })
.frame(width: metrics.sideKeyWidth + 10)
grayKey(text: actions.returnLabel, active: true,
bold: true) {
tapReturn()
}
.frame(width: actions.returnLabel.count > 2
? metrics.returnLongWidth : metrics.returnWidth)
}
.frame(height: metrics.bottomHeight)
}
}

private func symbolKey(_ s: String) -> some View {
let isCustom = customSymbols.contains(s)
return SymbolKeyView(
text: s,
isCustom: isCustom,
fontSize: metrics.candidateFont,
cornerRadius: metrics.cornerRadius,
onTap: {
insertPunctuation(s)
},
onLongPress: {
toggleCustomSymbol(s)
})
}

// MARK: - 表情

private var emojiPanel: some View {
let categories: [(String, [String])] = [
("常用", ["😀", "😂", "🥰", "😍", "😘", "😎", "🤔",
"😅", "😭", "😡", "👍", "👏", "🙏", "💪",
"❤️", "🔥", "🎉", "✨", "🌹", "🍻", "☕",
"🚀", "💯", "🆗", "👌", "🤝", "🫡", "🥳"]),
("脸", ["😀", "😁", "😆", "🤣", "😊", "😇", "🙂",
"🙃", "😉", "😌", "😴", "🤤", "😷", "🤒",
"🥵", "🥶", "😱", "😳", "🥺", "😤", "🤯",
"🥴", "😵", "🤠", "🥸", "😈", "💀", "👻"]),
("手势", ["👍", "👎", "👏", "🙌", "👐", "🤲", "🙏",
"✌️", "🤞", "🤟", "🤘", "👌", "🤌", "🤏",
"👈", "👉", "👆", "👇", "☝️", "✋", "🤚",
"🖐️", "🖖", "👋", "🤙", "💪", "🦾", "🖕"]),
("物品", ["📱", "💻", "⌚", "🎧", "📷", "🔋", "💡",
"💰", "💳", "🧾", "📦", "🎁", "🛒", "🏠",
"🚗", "✈️", "🚄", "☀️", "🌙", "⭐", "🌈",
"❄️", "🌧️", "🍎", "🍔", "🍺", "🎂", "⚽"]),
]
// 跨分类去重：常用里有的，脸/手势里不再重复。
let dedupedCategories: [(String, [String])] = {
var seen = Set<String>()
return categories.map { cat in
(cat.0, cat.1.filter { seen.insert($0).inserted })
}
}()
return VStack(spacing: 6) {
HStack(spacing: 6) {
ForEach(dedupedCategories.indices, id: \.self) { i in
Button(dedupedCategories[i].0) { emojiCategory = i}
.font(.system(size: metrics.grayFont,
weight: .bold))
.foregroundStyle(emojiCategory == i
? Color.white: KBColor.text)
.padding(.horizontal, 18)
.frame(height: 44)
.kbGlass(Capsule(), tint: emojiCategory == i
? KBColor.accentFill.opacity(0.88): nil)
.contentShape(Capsule())
.buttonStyle(.plain)
}
Spacer()
Button {
tapDelete()
} label: {
Image(systemName: "delete.left")
.font(.system(size: metrics.grayFont + 3,
weight: .semibold))
.foregroundStyle(KBColor.text)
.frame(width: 64, height: 44)
.kbGlass(Capsule(),
tint: KBColor.keyGray.opacity(0.55))
.contentShape(Capsule())
}
.buttonStyle(.plain)
.accessibilityLabel("删除")
}
ScrollView(showsIndicators: false) {
LazyVGrid(
columns: Array(repeating: GridItem(
.flexible(), spacing: metrics.keySpacing),
count: metrics.gridColumns),
spacing: metrics.keySpacing) {
ForEach(dedupedCategories[emojiCategory].1,
id: \.self) { e in
Button {
insertPunctuation(e)
} label: {
Text(e)
.font(.system(size: 29))
.frame(maxWidth:.infinity)
.frame(height: metrics.bottomHeight + 4)
.contentShape(Rectangle())
}
.buttonStyle(KBKeyButtonStyle())
}
}
}
.simultaneousGesture(
DragGesture(minimumDistance: 24)
.onEnded { value in
guard abs(value.translation.width)
> abs(value.translation.height) * 1.5
else { return }
if value.translation.width < -40 {
emojiCategory = min(
emojiCategory + 1,
dedupedCategories.count - 1)
haptic()
} else if value.translation.width > 40 {
emojiCategory = max(emojiCategory - 1, 0)
haptic()
}
})
}
}

// MARK: - 剪贴板（需完全访问，最近 20 条）

private var clipboardPanel: some View {
Group {
if !actions.hasFullAccess {
panelNotice(
icon: "lock.fill",
title: "需开启完全访问",
body: "系统设置 → 通用 → 键盘 → YANG键盘")
} else if clipItems.isEmpty {
panelNotice(
icon: "doc.on.clipboard",
title: "剪贴板是空的",
body: "复制后点按上屏")
} else {
VStack(spacing: 6) {
HStack(spacing: 8) {
Text("剪贴板")
.font(.system(size: metrics.grayFont, weight: .bold))
.foregroundStyle(KBColor.text)
Spacer()
Button(clipRecord ? "记录开" : "记录关") {
clipRecord.toggle()
KBSettings.sharedDefaults().set(
clipRecord, forKey: "yang-kb-clip-record")
haptic()
}
.font(.system(size: metrics.grayFont, weight: .bold))
.frame(minHeight: 44)
.foregroundStyle(clipRecord
? KBColor.accent : KBColor.secondary)
.buttonStyle(.plain)
Button("清空") {
clipItems = []
KBSettings.sharedDefaults().set(
[String](), forKey: "yang-kb-clip-history")
haptic()
}
.font(.system(size: metrics.grayFont, weight: .bold))
.frame(minHeight: 44)
.foregroundStyle(KBColor.text)
.buttonStyle(.plain)
Button("返回键盘") { closePanel() }
.font(.system(size: metrics.grayFont, weight: .bold))
.frame(minHeight: 44)
.foregroundStyle(KBColor.accent)
.buttonStyle(.plain)
}
.frame(height: 48)
ScrollView(showsIndicators: false) {
LazyVStack(spacing: 6) {
ForEach(clipItems, id: \.self) { item in
HStack(spacing: 8) {
Button {
insertPunctuation(item)
} label: {
Text(item)
.font(.system(size: metrics.candidateFont - 1))
.foregroundStyle(
KBColor.text)
.lineLimit(2)
.multilineTextAlignment(
.leading)
.frame(
maxWidth:.infinity,
alignment:.leading)
.contentShape(
Rectangle())
}
.buttonStyle(.plain)
Button {
addPhrase(item)
} label: {
Image(systemName:
"text.badge.plus")
.font(.system(size: metrics.grayFont + 4))
.frame(width: 48, height: 48)
.contentShape(Rectangle())
.foregroundStyle(
KBColor.accent)
}
.buttonStyle(.plain)
.accessibilityLabel("存为常用语")
Button {
removeClip(item)
} label: {
Image(systemName: "trash")
.font(.system(size: metrics.grayFont + 4))
.frame(width: 48, height: 48)
.contentShape(Rectangle())
.foregroundStyle(
KBColor.text)
}
.buttonStyle(.plain)
.accessibilityLabel("删除这条")
}
.padding(.horizontal, 14)
.padding(.vertical, 6)
.kbKeySurface(RoundedRectangle(cornerRadius: 14,
style:.continuous), fill: KBColor.keyWhite)
}
}
.padding(.vertical, 2)
}
}
}
}
.onAppear { loadClipboard()}
}

private func loadClipboard() {
guard actions.hasFullAccess else { return}
let defaults = KBSettings.sharedDefaults()
var history = defaults.stringArray(
forKey: "yang-kb-clip-history") ?? []
if clipRecord, !actions.isSecure(),
let current = UIPasteboard.general.string?
.trimmingCharacters(in:.whitespacesAndNewlines),
!current.isEmpty, current.count <= 500 {
history.removeAll { $0 == current}
history.insert(current, at: 0)
history = Array(history.prefix(20))
defaults.set(history, forKey: "yang-kb-clip-history")
}
clipItems = history
}

private func removeClip(_ item: String) {
clipItems.removeAll { $0 == item}
KBSettings.sharedDefaults().set(
clipItems, forKey: "yang-kb-clip-history")
}

// MARK: - 常用语

private var phrasesPanel: some View {
let presets: [(String, [String])] = [
("门店", [
"您好，这款现在有优惠，我给您算一下到手价。",
"有现货，今天就能拿走。",
"国补需要身份证和云闪付，我帮您操作。",
"分期免息，首付很低。",
"以旧换新还能再抵一部分。",
"我加您微信，把参数和报价发您。",
"稍等，我帮您查一下库存。",
"这款续航和快充都很强，日常用足够了。",
]),
("日常", [
"好的，收到。", "马上到。", "稍等一下。",
"没问题，包在我身上。", "谢谢！", "辛苦了。",
"路上注意安全。", "到家跟我说一声。",
]),
]
return VStack(spacing: 6) {
panelHeader("常用语")
ScrollView(showsIndicators: false) {
LazyVStack(alignment:.leading, spacing: 8) {
if !customPhrases.isEmpty {
phraseSectionTitle("我的常用语")
ForEach(customPhrases, id: \.self) { p in
HStack(spacing: 8) {
phraseButton(p)
Button {
removePhrase(p)
} label: {
Image(systemName: "trash")
.font(.system(size: metrics.grayFont + 4))
.frame(width: 48, height: 48)
.contentShape(Rectangle())
.foregroundStyle(
KBColor.text)
}
.buttonStyle(.plain)
.accessibilityLabel("删除常用语")
}
}
}
ForEach(presets, id: \.0) { section in
phraseSectionTitle(section.0)
ForEach(section.1.filter {
!customPhrases.contains($0)
}, id: \.self) { p in
phraseButton(p)
}
}
}
.padding(.vertical, 2)
}
}
}

private func phraseSectionTitle(_ title: String) -> some View {
Text(title)
.font(.system(size: metrics.grayFont, weight: .bold))
.foregroundStyle(KBColor.secondary)
.padding(.leading, 4)
}

private func phraseButton(_ p: String) -> some View {
Button {
insertPunctuation(p)
} label: {
Text(p)
.font(.system(size: metrics.candidateFont - 1))
.foregroundStyle(KBColor.text)
.multilineTextAlignment(.leading)
.frame(maxWidth:.infinity, alignment:.leading)
.padding(.horizontal, 14)
.padding(.vertical, 14)
.kbKeySurface(RoundedRectangle(cornerRadius: 14,
style:.continuous), fill: KBColor.keyWhite)
.contentShape(Rectangle())
}
.buttonStyle(.plain)
}

private func loadCustomPhrases() {
customPhrases = KBSettings.sharedDefaults()
.stringArray(forKey: "yang-kb-phrases") ?? []
}

private func addPhrase(_ p: String) {
guard !customPhrases.contains(p) else { return}
customPhrases.insert(p, at: 0)
customPhrases = Array(customPhrases.prefix(50))
KBSettings.sharedDefaults().set(
customPhrases, forKey: "yang-kb-phrases")
}

private func removePhrase(_ p: String) {
customPhrases.removeAll { $0 == p}
KBSettings.sharedDefaults().set(
customPhrases, forKey: "yang-kb-phrases")
}

    // MARK: - 语音面板（未录音时：开始 / 兜底）

    private var voicePanel: some View {
        VStack(spacing: 14) {
            panelHeader("语音")
            Spacer(minLength: 0)
            Button {
                haptic()
                voiceReview = nil
                voiceInserted = ""
                voiceFromSpace = false
                voiceFinishing = false
                voice.onSilenceTimeout = { [self] in
                    finishVoiceReview()
                }
                voice.start(fullAccess: actions.hasFullAccess,
                            hints: voiceHints)
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 96, height: 96)
                    .kbGlass(Circle(),
                             tint: KBColor.accentFill
                                 .opacity(0.82),
                             clear: true)
                    .shadow(color: KBColor.accentFill.opacity(0.35),
                            radius: 10, y: 4)
                    .contentShape(Circle())
            }
            .buttonStyle(KBKeyButtonStyle())
            .accessibilityLabel("开始语音输入")
            if case .denied(let message) = voice.state {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(KBColor.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Button("打开 YANG 语音") {
                    actions.openURL("yangkeyboard://voice")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KBColor.accent)
                .buttonStyle(.plain)
            } else {
                Text("点麦克风说话，或长按空格")
                    .font(.footnote)
                    .foregroundStyle(KBColor.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }

    // MARK: - 键盘设置（只留高度，默认好用）
    // 布局在「键盘选择」一个入口；工具栏固定；
    // 单手/悬浮/定制已砍，不堆设置。

    private var settingsPanel: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                panelHeader("键盘设置")
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("键盘高度")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KBColor.text)
                        Spacer()
                        Text("\(Int(effectiveHeight))")
                            .font(.footnote)
                            .foregroundStyle(KBColor.secondary)
                    }
                    Slider(value: Binding(
                        get: { settings.height },
                        set: { value in
                            settings.height = value
                            actions.setHeight(metrics
                                .effectiveHeight(base: value))
                        }), in: 258...386, step: 4)
                        .tint(KBColor.accent)
                }
                Text("普通 iPhone 键盘尺寸；高度滑杆直接调整键盘高度。")
                    .font(.footnote)
                    .foregroundStyle(KBColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // 完全离线：只提供本地功能开关，不出现联网或
                // 在线语言模型入口。语音固定使用系统端上识别。
                Label("完全离线 · 无在线语言模型",
                      systemImage: "checkmark.shield.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KBColor.accent)
                Text("全部在本机完成；语音强制端上识别。")
                    .font(.caption2)
                    .foregroundStyle(KBColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                settingToggle("本地热词", subtitle: "仅使用内置词表，不下载、不上传",
                              isOn: $settings.hotwords)
                settingToggle("模糊拼音", isOn: $settings.fuzzy)
                settingToggle("个人学习", isOn: $settings.learning)
                settingToggle("表情联想",
                              isOn: $settings.emojiAssoc)
                HStack {
                    Text("按键反馈")
                        .font(.subheadline)
                        .foregroundStyle(KBColor.text)
                    Spacer()
                    Picker("按键反馈",
                           selection: $settings.hapticLevel) {
                        Text("关").tag(0)
                        Text("弱").tag(1)
                        Text("中").tag(2)
                        Text("强").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 168)
                }
                HStack(spacing: 6) {
                    Image(systemName: actions.hasFullAccess
                          ? "checkmark.circle.fill" : "lock.fill")
                        .foregroundStyle(actions.hasFullAccess
                            ? KBColor.accent : KBColor.secondary)
                    Text(actions.hasFullAccess
                         ? "完全访问已开启"
                         : "完全访问未开启（语音/剪贴板需要）")
                        .font(.footnote)
                        .foregroundStyle(KBColor.secondary)
                }
                HStack(spacing: 10) {
                    Button("复制诊断") { runFeature("diag") }
                        .font(.system(size: metrics.grayFont,
                                      weight: .semibold))
                        .foregroundStyle(KBColor.accent)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .kbGlass(Capsule())
                        .buttonStyle(KBKeyButtonStyle())
                    Button("清空学习数据") {
                        runFeature("clearLearn")
                    }
                    .font(.system(size: metrics.grayFont,
                                  weight: .semibold))
                    .foregroundStyle(Color.red)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .kbGlass(Capsule())
                    .buttonStyle(KBKeyButtonStyle())
                }
                Text("YANG 键盘 " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                    .font(.caption2)
                    .foregroundStyle(KBColor.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private func settingToggle(_ title: String,
                               subtitle: String? = nil,
                               isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(KBColor.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(KBColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(KBColor.accent)
        .onChange(of: isOn.wrappedValue) { _ in
            candidateTick += 1
        }
    }

    // MARK: - 文本工具（本地规则润色/精简，
    // 翻译仅小词典、未接入在线翻译，如实标注）

    private var textToolsPanel: some View {
        let source = String(actions.contextBefore()
            .suffix(120))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(spacing: 6) {
            panelHeader("润色")
            if source.isEmpty {
                panelNotice(
                    icon: "wand.and.stars",
                    title: "先输入一段文字",
                    body: "润色/精简在本地完成，不上传")
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading,
                               spacing: 8) {
                        toolRow("润色 · 本地规则",
                                TextTools.polish(source))
                        toolRow("精简 · 本地规则",
                                TextTools.condense(source))
                        if let translated =
                            TextTools.translate(source) {
                            toolRow("翻译 · 本地词典",
                                    translated)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    /// 润色结果替换原文，而不是追加在原文后面造成重复。
    private func replaceSource(with result: String) {
        haptic()
        let source = String(actions.contextBefore().suffix(120))
        guard !source.isEmpty, !result.isEmpty else {
            showNotice("没有可替换的文字")
            return
        }
        for _ in source { actions.deleteBackward() }
        actions.insert(result)
        lastCommitted = ""
        showAssociations = false
        closePanel()
        showNotice("已替换为处理结果")
    }

    private func toolRow(_ title: String,
                         _ result: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KBColor.secondary)
            if let result, !result.isEmpty {
                Button {
                    replaceSource(with: result)
                } label: {
                    Text(result)
                        .font(.system(
                            size: metrics.candidateFont - 1))
                        .foregroundStyle(KBColor.text)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity,
                               alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .kbKeySurface(RoundedRectangle(
                            cornerRadius: 14,
                            style: .continuous),
                            fill: KBColor.keyWhite)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func panelNotice(icon: String, title: String,
                             body: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(KBColor.secondary)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KBColor.text)
            Text(body)
                .font(.footnote)
                .foregroundStyle(KBColor.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("返回键盘") { closePanel() }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(KBColor.accent)
                .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 键帽按压反馈：轻微缩放 + 变暗 spring，松开弹回。
/// 按压不大幅缩小/变淡（保对比与可读性）；
/// 缩放只作用于渲染层，不改变布局与命中区域。
struct KBKeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.22,
                               dampingFraction: 0.72),
                       value: configuration.isPressed)
    }
}

/// 液态玻璃气泡预览：clear 玻璃大泡 + 融合小尖角
/// （同容器内原生融合，低版本毛玻璃），果冻 spring
/// 弹出；武装符号/数字时整泡染蓝、白字，一眼确认
/// 松手将上屏什么。hint 小字预告上滑符号。
struct KBBubble: View {
    var title: String
    var hint: String
    var armed: Bool
    var textColor: Color

    var body: some View {
        KBGlassContainer(spacing: 2) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 6,
                                 style: .continuous)
                    .fill(Color.clear)
                    .frame(width: 22, height: 22)
                    .kbGlass(RoundedRectangle(
                        cornerRadius: 6, style: .continuous),
                        tint: armed
                            ? KBColor.accentFill.opacity(0.85)
                            : KBColor.keyWhite.opacity(0.35),
                        clear: true)
                    .rotationEffect(.degrees(45))
                    .offset(y: 9)
                VStack(spacing: 0) {
                    Text(title)
                        .font(.system(size: 38,
                                      weight: .semibold,
                                      design: .rounded))
                    if !hint.isEmpty, !armed {
                        Text(hint)
                            .font(.system(size: 13,
                                          weight: .bold,
                                          design: .rounded))
                            .opacity(0.6)
                    }
                }
                .foregroundStyle(armed ? Color.white
                                 : textColor)
                .frame(width: 72, height: 78)
                .kbGlass(RoundedRectangle(
                    cornerRadius: 22, style: .continuous),
                    tint: armed
                        ? KBColor.accentFill.opacity(0.85)
                        : KBColor.keyWhite.opacity(0.35),
                    clear: true)
            }
        }
        .shadow(color: .black.opacity(0.20),
                radius: 10, y: 4)
        .allowsHitTesting(false)
    }
}

/// 26 键字母键：按下气泡预览（放大字母浮在键上方），
/// 上滑超过阈值或长按 0.45s 气泡切成符号、松手
/// 上屏符号；普通点按上屏字母/进组字。
struct LetterKeyView: View {
    var label: String
    var symbol: String
    var fill: Color
    var textColor: Color
    var accent: Color
    var fontSize: CGFloat = 22
    var cornerRadius: CGFloat = 10
    var swipeThreshold: CGFloat = 26
    var onTap: () -> Void
    var onSymbol: () -> Void

    @State private var pressing = false
    @State private var swipedUp = false
    @State private var longPressed = false
    @State private var timer: Timer?

    private var symbolArmed: Bool { swipedUp || longPressed }

    var body: some View {
        Text(label)
            .font(.system(size: fontSize, weight: .medium,
                          design: .rounded))
            .foregroundStyle(symbolArmed ? Color.white
                             : textColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .kbKeySurface(RoundedRectangle(
                cornerRadius: cornerRadius, style: .continuous),
                fill: symbolArmed ? accent : fill)
            .scaleEffect(pressing ? 0.96 : 1)
            .overlay(alignment: .top) {
                if pressing {
                    KBBubble(title: symbolArmed ? symbol
                                 : label.uppercased(),
                             hint: symbol,
                             armed: symbolArmed,
                             textColor: textColor)
                        .offset(y: -86)
                        .transition(.scale(scale: 0.55,
                                           anchor: .bottom)
                            .combined(with: .opacity))
                }
            }
            .zIndex(pressing ? 10 : 0)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !pressing {
                        pressing = true
                        swipedUp = false
                        longPressed = false
                        timer?.invalidate()
                        timer = Timer.scheduledTimer(
                            withTimeInterval: 0.45,
                            repeats: false) { _ in
                            longPressed = true
                        }
                    }
                    if value.translation.height
                        < -swipeThreshold {
                        swipedUp = true
                    } else if value.translation.height > -8 {
                        swipedUp = false
                    }
                }
                .onEnded { _ in
                    timer?.invalidate()
                    timer = nil
                    let armed = symbolArmed
                    pressing = false
                    swipedUp = false
                    longPressed = false
                    if armed {
                        onSymbol()
                    } else {
                        onTap()
                    }
                })
            .animation(.spring(response: 0.30,
                               dampingFraction: 0.62),
                       value: pressing)
            .animation(.spring(response: 0.24,
                               dampingFraction: 0.75),
                       value: symbolArmed)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { onTap() }
            .accessibilityAction(named: Text("输入符号 \(symbol)")) {
                onSymbol()
            }
            .onDisappear {
                timer?.invalidate()
                timer = nil
            }
    }
}

/// 九宫格键：点按组字，长按 0.45s 直接上屏数字，
/// 按下缩放 + 气泡预览数字。
struct T9KeyView: View {
    var label: String
    var digit: String
    var fill: Color
    var textColor: Color
    var secondary: Color
    var fontSize: CGFloat = 18
    var cornerRadius: CGFloat = 10
    var onTap: () -> Void
    var onLongPress: () -> Void

    @State private var pressing = false
    @State private var longPressed = false
    @State private var timer: Timer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Text(label)
                .font(.system(size: fontSize, weight: .semibold,
                              design: .rounded))
                .foregroundStyle(longPressed ? Color.white
                                 : textColor)
                .frame(maxWidth: .infinity,
                       maxHeight: .infinity)
            Text(digit)
                .font(.system(size: fontSize * 0.62,
                              weight: .bold))
                .foregroundStyle(longPressed ? Color.white
                                 : secondary)
                .padding(.top, 5)
                .padding(.trailing, 7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .kbKeySurface(RoundedRectangle(
            cornerRadius: cornerRadius, style: .continuous),
            fill: longPressed ? KBColor.accentFill : fill)
        .scaleEffect(pressing ? 0.96 : 1)
        .overlay(alignment: .top) {
            if pressing {
                KBBubble(title: digit, hint: label,
                         armed: longPressed,
                         textColor: textColor)
                    .offset(y: -86)
                    .transition(.scale(scale: 0.55,
                                       anchor: .bottom)
                        .combined(with: .opacity))
            }
        }
        .zIndex(pressing ? 10 : 0)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !pressing else { return }
                pressing = true
                longPressed = false
                timer?.invalidate()
                timer = Timer.scheduledTimer(
                    withTimeInterval: 0.45,
                    repeats: false) { _ in
                    longPressed = true
                }
            }
            .onEnded { _ in
                timer?.invalidate()
                timer = nil
                let wasLong = longPressed
                pressing = false
                longPressed = false
                if wasLong {
                    onLongPress()
                } else {
                    onTap()
                }
            })
        .animation(.spring(response: 0.30,
                           dampingFraction: 0.62),
                   value: pressing)
        .animation(.spring(response: 0.24,
                           dampingFraction: 0.75),
                   value: longPressed)
        .accessibilityLabel("\(label)，数字 \(digit)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { onTap() }
        .accessibilityAction(named: Text("输入数字 \(digit)")) {
            onLongPress()
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }
}

/// 删除键：按下立即删一字，长按连删并加速
/// （0.09s → 0.05s → 0.03s），松手即停。
struct DeleteKeyView: View {
    var fill: Color
    var textColor: Color
    var iconSize: CGFloat = 21
    var cornerRadius: CGFloat = 10
    var swipeThreshold: CGFloat = 26
    var onDelete: () -> Void
    /// 上滑清除组字（不删输入框已有文字）。
    var onSwipeUp: (() -> Void)? = nil
    /// 下滑删一词。
    var onSwipeDown: (() -> Void)? = nil

    @State private var timer: Timer?
    @State private var pressing = false
    @State private var repeatCount = 0
    @State private var swipedUp = false
    @State private var swipedDown = false

    var body: some View {
        Image(systemName: "delete.left")
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .kbKeySurface(RoundedRectangle(
                cornerRadius: cornerRadius, style: .continuous),
                fill: fill)
            .scaleEffect(pressing ? 0.96 : 1)
            .opacity(pressing ? 0.85 : 1)
            .animation(.spring(response: 0.22,
                               dampingFraction: 0.72),
                       value: pressing)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if value.translation.height
                        < -swipeThreshold,
                       !swipedUp, let onSwipeUp {
                        swipedUp = true
                        timer?.invalidate()
                        timer = nil
                        onSwipeUp()
                        return
                    }
                    if value.translation.height
                        > swipeThreshold,
                       !swipedDown, let onSwipeDown {
                        swipedDown = true
                        timer?.invalidate()
                        timer = nil
                        onSwipeDown()
                        return
                    }
                    // 已触发上滑/下滑后，后续移动事件不能
                    // 又落入普通删除并启动连删。
                    guard !swipedUp, !swipedDown else { return }
                    guard !pressing else { return }
                    pressing = true
                    repeatCount = 0
                    onDelete()
                    scheduleRepeat(after: 0.45)
                }
                .onEnded { _ in
                    pressing = false
                    swipedUp = false
                    swipedDown = false
                    timer?.invalidate()
                    timer = nil
                })
            .accessibilityLabel("删除，上滑清除组字，下滑删一词")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { onDelete() }
            .onDisappear {
                pressing = false
                timer?.invalidate()
                timer = nil
            }
    }

    private func scheduleRepeat(after delay: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(
            withTimeInterval: delay, repeats: false) { _ in
            guard pressing, !swipedUp, !swipedDown else {
                timer?.invalidate()
                timer = nil
                return
            }
            repeatCount += 1
            onDelete()
            // 连删加速：删得越多间隔越短。
            let next: TimeInterval = repeatCount < 6 ? 0.09
                : repeatCount < 16 ? 0.05 : 0.03
            scheduleRepeat(after: next)
        }
    }
}

/// 左字符键：点按上屏，下滑直达自定义快捷符号。
struct PunctKeyView: View {
    var text: String
    var fontSize: CGFloat = 16
    var cornerRadius: CGFloat = 10
    var swipeThreshold: CGFloat = 26
    var onTap: () -> Void
    var onSwipeDown: () -> Void

    @State private var pressing = false
    @State private var swiped = false

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(KBColor.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .kbKeySurface(RoundedRectangle(
                cornerRadius: cornerRadius, style: .continuous),
                fill: KBColor.keyGray)
            .scaleEffect(pressing ? 0.96 : 1)
            .opacity(pressing ? 0.85 : 1)
            .animation(.spring(response: 0.22,
                               dampingFraction: 0.72),
                       value: pressing)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    pressing = true
                    if value.translation.height
                        > swipeThreshold, !swiped {
                        swiped = true
                        onSwipeDown()
                    }
                }
                .onEnded { _ in
                    pressing = false
                    if !swiped { onTap() }
                    swiped = false
                })
            .accessibilityLabel("\(text)，下滑自定义符号")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { onTap() }
            .accessibilityAction(named: Text("打开自定义符号")) {
                onSwipeDown()
            }
    }
}

/// 符号键：点按上屏，长按增删自定义快捷
/// （自定义的带浅绿底，一眼能分）。
struct SymbolKeyView: View {
    var text: String
    var isCustom: Bool
    var fontSize: CGFloat = 18
    var cornerRadius: CGFloat = 10
    var onTap: () -> Void
    var onLongPress: () -> Void

    @State private var pressing = false
    @State private var longPressed = false
    @State private var timer: Timer?

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .medium,
                          design: .rounded))
            .foregroundStyle(KBColor.text)
            .frame(maxWidth: .infinity,
                   maxHeight: .infinity)
            .kbKeySurface(RoundedRectangle(
                cornerRadius: cornerRadius, style: .continuous),
                fill: isCustom
                    ? KBColor.accentFill.opacity(0.30)
                    : KBColor.keyWhite)
            .scaleEffect(pressing ? 0.96 : 1)
            .animation(.spring(response: 0.22,
                               dampingFraction: 0.72),
                       value: pressing)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressing else { return }
                    pressing = true
                    longPressed = false
                    timer?.invalidate()
                    timer = Timer.scheduledTimer(
                        withTimeInterval: 0.45,
                        repeats: false) { _ in
                        longPressed = true
                        onLongPress()
                    }
                }
                .onEnded { _ in
                    timer?.invalidate()
                    timer = nil
                    pressing = false
                    if !longPressed { onTap() }
                    longPressed = false
                })
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { onTap() }
            .accessibilityAction(named: Text(isCustom ? "取消快捷符号" : "设为快捷符号")) {
                onLongPress()
            }
            .onDisappear {
                timer?.invalidate()
                timer = nil
            }
    }
}

/// 空格键（微信式）：中间麦克风图标；短按 = 空格/
/// 选首候选，长按 0.45s 开始录音松手上屏，
/// 左右滑动移动光标（每滑约 12pt 移一字，
/// 滑过阈值后不再触发点按/长按语音）。
struct SpaceKeyView: View {
    var fill: Color
    var textColor: Color
    var listening: Bool
    var fontSize: CGFloat = 16
    var cornerRadius: CGFloat = 10
    /// 光标滑动步距。
    var cursorStep: CGFloat = 12
    var onTap: () -> Void
    var onLongPressStart: () -> Void
    var onLongPressEnd: () -> Void
    var onSwipeUpCancel: (() -> Void)? = nil
    var onCursorMove: (Int) -> Void

    @State private var timer: Timer?
    @State private var pressing = false
    @State private var longPressed = false
    @State private var cursorMoved = false
    @State private var lastCursorStep = 0
    @State private var cancelled = false

    var body: some View {
        ZStack {
            if cursorMoved {
                Text("◀ ▶")
                    .font(.system(size: fontSize,
                                  weight: .semibold))
                    .foregroundStyle(listening ? Color.white : textColor)
            } else {
                // 麦克风 +「空格」双标识：短按空格/选首选、
                // 长按语音，双标识分清。
                HStack(spacing: 8) {
                    Image(systemName: listening
                          ? "waveform" : "mic.fill")
                        .font(.system(size: fontSize + 2,
                                      weight: .semibold))
                    Text(listening ? "录音中" : "空格")
                        .font(.system(size: fontSize,
                                      weight: .semibold))
                }
                .foregroundStyle(listening ? Color.white : textColor)
                .scaleEffect(listening ? 1.15 : 1)
                .animation(.spring(response: 0.3,
                                   dampingFraction: 0.6),
                           value: listening)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .kbKeySurface(RoundedRectangle(
            cornerRadius: cornerRadius, style: .continuous),
            fill: listening ? Color.red : fill)
        .scaleEffect(pressing && !longPressed ? 0.98 : 1)
        .opacity(pressing && !longPressed ? 0.88 : 1)
        .animation(.spring(response: 0.22,
                           dampingFraction: 0.72),
                   value: pressing)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !cancelled else { return }
                if !pressing {
                    pressing = true
                    longPressed = false
                    cursorMoved = false
                    cancelled = false
                    lastCursorStep = 0
                    timer?.invalidate()
                    timer = Timer.scheduledTimer(
                        withTimeInterval: 0.45,
                        repeats: false) { _ in
                        // 已滑动移光标就不再触发语音。
                        guard !cursorMoved else { return }
                        longPressed = true
                        onLongPressStart()
                    }
                }
                // 长按录音中上滑撤回。
                if longPressed,
                   value.translation.height < -40 {
                    longPressed = false
                    cancelled = true
                    timer?.invalidate()
                    timer = nil
                    onSwipeUpCancel?()
                    return
                }
                // 左右滑移光标：长按录音中不移。
                guard !longPressed else { return }
                let step = Int(value.translation.width
                               / cursorStep)
                if step != lastCursorStep {
                    if abs(value.translation.width)
                        > cursorStep + 6 {
                        cursorMoved = true
                    }
                    if cursorMoved {
                        onCursorMove(step - lastCursorStep)
                    }
                    lastCursorStep = step
                }
            }
            .onEnded { _ in
                timer?.invalidate()
                timer = nil
                pressing = false
                if cancelled {
                    // 上滑取消已经处理录音与实时文字，松手
                    // 不能再走完成或普通空格点击。
                } else if longPressed {
                    longPressed = false
                    onLongPressEnd()
                } else if !cursorMoved {
                    onTap()
                }
                cursorMoved = false
                lastCursorStep = 0
                cancelled = false
            })
        .accessibilityLabel("空格，长按语音输入，左右滑移动光标")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { onTap() }
        .accessibilityAction(named: Text("光标左移")) {
            onCursorMove(-1)
        }
        .accessibilityAction(named: Text("光标右移")) {
            onCursorMove(1)
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }
}

/// 语音采集隐藏 WebView 的 SwiftUI 包装（只挂载
/// VoiceInput 持有的那一个实例，不重建）。
struct VoiceWebView: UIViewRepresentable {
    var webView: WKWebView
    func makeUIView(context: Context) -> WKWebView {
        webView
    }
    func updateUIView(_ uiView: WKWebView,
                      context: Context) {}
}
