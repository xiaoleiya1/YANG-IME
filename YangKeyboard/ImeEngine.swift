import Foundation

/// YANG 输入法引擎（6.3 完全重构）。
///
/// 架构借鉴开源输入法的分层思路（Rime 的
/// segmentor / translator / dictionary / user-dict
/// 学习、Trime/Fcitx 的候选与组字模型），但全部用
/// 原生 Swift 重写：不嵌 librime C++（键盘扩展内存
/// 与构建风险），不复制任何 GPL 代码/词库，词库为
/// 手工整理的日常 + 门店常用词。
///
/// 旧引擎根因：候选只做整串精确/前缀匹配，长拼音串
/// （nihaoma、rongyaoshouji）无切分 → 候选消失；
/// 选候选整串清空 → 没法连续打长句。
///
/// 新引擎：
/// - DP 切分：音节边 + 词组边 + 未打完的尾音节
///   前缀边 + 简拼首字母边（nh→你好、rysj→荣耀
///   手机），整句最佳路径候选置首。
/// - 候选带 consumed（消耗的组字长度）：选候选只
///   消耗这一段，剩余组字继续出候选，连续打长句
///   永不无候选；任何输入都有兜底候选（组字串
///   本身），永远有上屏出口。
/// - 词组候选、单字候选、词组前缀联想、尾部
///   联想（你好→你好吗/呀）。
/// - T9 同理按数字编码 DP 切分（64426→你好，
///   6442662→你好吗），并给出拼音筛选选项。
/// - 用户选词学习调频：选词计数存 App Group
///   defaults（无完全访问时退回本机 defaults），
///   下次同编码排序提前，DP 路径也吃学习权重。
/// - 组字串显示切分（ni'hao'ma）。

struct ImeCandidate: Identifiable, Equatable {
    enum Kind: Equatable {
        case sentence   // 整句最佳路径
        case word       // 词组（精确或前缀段）
        case char       // 单字
        case prediction // 未打完的词组联想
        case initials   // 简拼
        case raw        // 组字串本身兜底
        case english
        case correction // 本地纠错（近音/邻键/拼写）
        case association // 上下文联想
        case custom     // 自定义短语（最高优先级）
        case hotword    // 本地热词表（不抢私词）
        case emoji      // 表情联想
    }
    var text: String
    /// 选这个候选消耗多少个组字字符（拼音字母或
    /// T9 数字）；剩余组字保留继续出候选。
    var consumed: Int
    /// 对应拼音编码（T9 拼音筛选、学习调频用）。
    var code: String
    var kind: Kind
    var score: Double
    var id: String { "\(text)|\(consumed)|\(code)" }
}

struct ImeResult {
    var candidates: [ImeCandidate] = []
    /// 切分显示，如 ni'hao'ma；T9 显示拼音切分。
    var segmented: String = ""
    /// T9 拼音筛选选项（首段音节），拼音模式为空。
    var syllableOptions: [String] = []
}

final class ImeEngine {
    static let shared = ImeEngine()

    private struct WordEntry {
        var text: String
        var freq: Int
    }

    private struct Edge {
        var to: Int
        var text: String
        var code: String
        var score: Double
        /// exact=词/音节精确；tail=未打完尾音节；
        /// initial=简拼首字母。整句路径质量取最低。
        var quality: Int // 2 exact, 1 tail, 0 initial
        var isWord: Bool = false
        var isRare: Bool = false
    }

    // MARK: 词库索引（懒构建一次，扩展内存友好）

    private lazy var syllables: [String: String] = {
        var dict = PinyinLexicon.syllables
        for (k, v) in Self.extraSyllables where dict[k] == nil {
            dict[k] = v
        }
        return dict
    }()

    private lazy var wordDict: [String: [WordEntry]] = {
        var dict: [String: [WordEntry]] = [:]
        func add(code: String, text: String, freq: Int) {
            var list = dict[code] ?? []
            if let i = list.firstIndex(where: {
                $0.text == text
            }) {
                if freq > list[i].freq { list[i].freq = freq }
            } else {
                list.append(WordEntry(text: text, freq: freq))
            }
            dict[code] = list
        }
        // 7.6 两端共用词表：全拼=词@词频，按词频
        // 降序；同码多词词频高者靠前（微信习惯：
        // 常用词第一、生僻词沉底）。
        for chunk in PinyinLexicon.bigWords {
            for token in chunk.split(separator: " ") {
                guard let eq = token.firstIndex(of: "="),
                      let at = token.lastIndex(of: "@")
                else { continue }
                let code = String(token[..<eq])
                let text = String(
                    token[token.index(after: eq)..<at])
                let freq = Int(
                    token[token.index(after: at)...]) ?? 50
                add(code: code, text: text, freq: freq)
            }
        }
        for code in dict.keys {
            dict[code]?.sort { $0.freq > $1.freq }
        }
        return dict
    }()

    private lazy var sortedWordCodes: [String] =
        wordDict.keys.sorted()

    /// 简拼索引：首字母串 → [(全拼, 词)]。
    private lazy var initialsIndex:
        [String: [(code: String, text: String, freq: Int)]] = {
        var index: [String: [(String, String, Int)]] = [:]
        for (code, entries) in wordDict {
            guard let parts = segmentSyllables(code),
                  parts.count >= 2 else { continue }
            let initials = parts.compactMap { $0.first }
                .map { String($0) }.joined()
            guard initials.count >= 2 else { continue }
            for e in entries {
                index[initials, default: []]
                    .append((code, e.text, e.freq))
            }
        }
        for key in index.keys {
            index[key]?.sort { $0.2 > $1.2 }
        }
        return index
    }()

    private lazy var sortedInitials: [String] =
        initialsIndex.keys.sorted()

    /// T9：数字编码 → 词 / 音节。
    private lazy var t9WordIndex:
        [String: [(code: String, text: String, freq: Int)]] = {
        var index: [String: [(String, String, Int)]] = [:]
        for (code, entries) in wordDict {
            let digits = Self.t9Encode(code)
            for e in entries {
                index[digits, default: []]
                    .append((code, e.text, e.freq))
            }
        }
        for key in index.keys {
            index[key]?.sort { $0.2 > $1.2 }
        }
        return index
    }()

    private lazy var sortedT9Codes: [String] =
        t9WordIndex.keys.sorted()

    /// T9 简拼：首字母数字签名 → 词（94→中国、
    /// 66→你们，与安卓 INITIALS_SIG 同规则）。
    private lazy var t9InitialsIndex:
        [String: [(code: String, text: String, freq: Int)]] = {
        var index: [String: [(String, String, Int)]] = [:]
        // 直接由 wordDict 构建，不先建 initialsIndex
        // 再保留一份：9键是主力布局，少一份全量索引
        // 就少几 MB 常驻（扩展 jetsam 上限极低）。
        for (code, entries) in wordDict {
            guard let parts = segmentSyllables(code),
                  parts.count >= 2 else { continue }
            let initials = parts.compactMap { $0.first }
                .map { String($0) }.joined()
            guard initials.count >= 2 else { continue }
            let digits = Self.t9Encode(initials)
            for e in entries where e.freq >= 75 {
                index[digits, default: []]
                    .append((code, e.text, e.freq))
            }
        }
        for key in index.keys {
            index[key]?.sort { $0.2 > $1.2 }
        }
        return index
    }()

    private lazy var t9SyllableIndex: [String: [String]] = {
        var index: [String: [String]] = [:]
        for syllable in syllables.keys {
            index[Self.t9Encode(syllable), default: []]
                .append(syllable)
        }
        for key in index.keys {
            index[key]?.sort {
                charRank(firstChar(of: $0))
                    < charRank(firstChar(of: $1))
            }
        }
        return index
    }()

    /// 常用字序（越靠前越常用），给单字/尾音节排序。
    private lazy var commonRank: [Character: Int] = {
        var rank: [Character: Int] = [:]
        for (i, ch) in Self.commonChars.enumerated()
        where rank[ch] == nil {
            rank[ch] = i
        }
        return rank
    }()

    private func charRank(_ ch: Character?) -> Int {
        guard let ch else { return 999 }
        return commonRank[ch] ?? 500
    }

    private func firstChar(of syllable: String) -> Character? {
        syllables[syllable]?.first
    }

    // MARK: 权重设置（与键盘设置页同一组 defaults）
    // 优先级：固定置顶 > 自定义短语 > 高频个人词
    // （含刚选临时上浮、长期不用衰减降权）> 上下文
    // 匹配 > 通用常用 > 热词 > 普通匹配。热词只加
    // 小分且个人词在场时不加，永不抢私词。

    /// 共享 defaults 只建一次。旧版每次读设置都新建
    /// UserDefaults(suiteName:)；而 learnBonus/
    /// weightBonus 在每个候选上都读开关，一次候选
    /// 计算就是几百次新建+查表，分配 churn 很大。
    static let sharedDefaults: UserDefaults =
        UserDefaults(suiteName: "group.com.yang.workbench")
        ?? .standard
    private static var settingCache:
        [String: (value: Bool, at: Date)] = [:]
    static func setting(_ key: String,
                        default fallback: Bool) -> Bool {
        // 5 秒 TTL：设置页改开关最多延迟 5 秒生效，
        // 换候选计算零 defaults 访问。
        let now = Date()
        if let hit = settingCache[key],
           now.timeIntervalSince(hit.at) < 5 {
            return hit.value
        }
        let value = sharedDefaults.object(forKey: key)
            as? Bool ?? fallback
        settingCache[key] = (value, now)
        return value
    }
    static var fuzzyEnabled: Bool {
        setting("yang-kb-fuzzy", default: true)
    }
    /// YANG 固定为完全离线输入法。保留旧设置 key 的读取
    /// 仅用于兼容历史数据，任何旧“联网开”值都不会生效。
    static var offlineEnabled: Bool { true }
    static var onlineEnabled: Bool { false }
    static var hotwordsEnabled: Bool {
        // 热词是编译进包内的本地词表，与在线语言模型无关。
        setting("yang-kb-hotwords", default: true)
    }
    static var emojiAssocEnabled: Bool {
        setting("yang-kb-emoji-assoc", default: true)
    }
    static var learningEnabled: Bool {
        setting("yang-kb-learning", default: true)
    }

    private var defaults: UserDefaults {
        Self.sharedDefaults
    }

    // MARK: 个人词库（与基础离线词库分离存储）
    // 基础词库编译在包内只读；个人学习/置顶/删词/
    // 自定义短语/个人 bigram 各自独立 key 存 App
    // Group，本机优先、敏感内容不上传（无任何网络
    // 请求；热词为包内本地表，开关关后更不请求）。

    private static let userDictKey = "yang-kb-userdict-v1"
    private static let userTsKey = "yang-kb-userdict-ts-v1"
    private static let pinnedKey = "yang-kb-pinned-v1"
    private static let demotedKey = "yang-kb-demoted-v1"
    private static let customKey = "yang-kb-custom-codes-v1"
    private static let bigramKey = "yang-kb-bigram-v1"

    private lazy var userCounts: [String: Int] = {
        defaults.dictionary(forKey: Self.userDictKey)
            as? [String: Int] ?? [:]
    }()
    private lazy var userLastUsed: [String: Double] = {
        defaults.dictionary(forKey: Self.userTsKey)
            as? [String: Double] ?? [:]
    }()
    private lazy var pinned: Set<String> = {
        Set(defaults.stringArray(forKey: Self.pinnedKey) ?? [])
    }()
    private lazy var demoted: Set<String> = {
        Set(defaults.stringArray(forKey: Self.demotedKey) ?? [])
    }()
    /// 自定义短语："code|text" 列表。
    private lazy var customEntries: [String] = {
        defaults.stringArray(forKey: Self.customKey) ?? []
    }()
    /// 个人 bigram："前文|下一词" → 次数。
    private lazy var personalBigrams: [String: Int] = {
        defaults.dictionary(forKey: Self.bigramKey)
            as? [String: Int] ?? [:]
    }()

    /// 个人数据版本号：任何学习/置顶/删词变更 +1，
    /// 候选缓存 key 带上它，变更后自动失效。
    private(set) var personalVersion = 0
    private var persistWork: DispatchWorkItem?

    /// 落盘防抖+后台：点候选时 learn+learnContext
    /// 连调两次，旧版同步写 12 次 App Group
    /// defaults（跨进程 cfprefsd）在主线程上，
    /// 正是点候选瞬间卡死/被杀的嫌疑之一。
    /// 现在合并为 1.5 秒后后台写一次快照。
    private func persistPersonal() {
        personalVersion += 1
        persistWork?.cancel()
        let counts = userCounts
        let lastUsed = userLastUsed
        let pinnedList = Array(pinned)
        let demotedList = Array(demoted)
        let customs = customEntries
        let bigrams = personalBigrams
        let defaults = self.defaults
        let work = DispatchWorkItem {
            defaults.set(counts, forKey: Self.userDictKey)
            defaults.set(lastUsed, forKey: Self.userTsKey)
            defaults.set(pinnedList, forKey: Self.pinnedKey)
            defaults.set(demotedList,
                         forKey: Self.demotedKey)
            defaults.set(customs, forKey: Self.customKey)
            defaults.set(bigrams, forKey: Self.bigramKey)
        }
        persistWork = work
        DispatchQueue.global(qos: .utility)
            .asyncAfter(deadline: .now() + 6,
                        execute: work)
    }

    /// 选词学习：计数 +1 并记时间（刚选上浮与
    /// 长期衰减都靠这个时间戳）。密码框由视图层
    /// 拦截、根本不调用到这里。
    func learn(code: String, text: String) {
        guard Self.learningEnabled,
              !code.isEmpty, !text.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        userCounts["\(code)|\(text)", default: 0] += 1
        userCounts["|\(text)", default: 0] += 1
        userLastUsed["\(code)|\(text)"] = now
        userLastUsed["|\(text)"] = now
        demoted.remove("\(code)|\(text)")
        demoted.remove("|\(text)")
        if userCounts.count > 800 {
            let kept = userCounts.sorted { $0.value > $1.value }
                .prefix(600)
            userCounts = Dictionary(
                uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
            userLastUsed = userLastUsed.filter {
                userCounts[$0.key] != nil
            }
        }
        persistPersonal()
    }

    /// 个人上下文学习：前文 → 刚选的词，下次同
    /// 前文后优先联想（读已输入文字预判）。
    func learnContext(prev: String, text: String) {
        guard Self.learningEnabled,
              !prev.isEmpty, !text.isEmpty,
              prev != text else { return }
        let key = "\(String(prev.suffix(4)))|\(text)"
        personalBigrams[key, default: 0] += 1
        if personalBigrams.count > 400 {
            let kept = personalBigrams
                .sorted { $0.value > $1.value }.prefix(300)
            personalBigrams = Dictionary(
                uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        persistPersonal()
    }

    /// 清空学习词频（置顶/自定义短语保留，单独管理）。
    func clearLearning() {
        userCounts = [:]
        userLastUsed = [:]
        personalBigrams = [:]
        demoted = []
        persistPersonal()
    }

    // 长按候选菜单数据层：置顶 / 删除该词 / 自定义。
    func isPinned(code: String, text: String) -> Bool {
        pinned.contains("\(code)|\(text)")
            || pinned.contains("|\(text)")
    }
    func setPinned(_ on: Bool, code: String, text: String) {
        let key = "\(code)|\(text)"
        if on {
            pinned.insert(key)
            demoted.remove(key)
        } else {
            pinned.remove(key)
        }
        persistPersonal()
    }
    /// 删除该词：清学习计数并沉底隐藏，再选一次恢复。
    func demote(code: String, text: String) {
        userCounts.removeValue(forKey: "\(code)|\(text)")
        userCounts.removeValue(forKey: "|\(text)")
        pinned.remove("\(code)|\(text)")
        demoted.insert("\(code)|\(text)")
        demoted.insert("|\(text)")
        persistPersonal()
    }
    func isDemoted(code: String, text: String) -> Bool {
        demoted.contains("\(code)|\(text)")
            || demoted.contains("|\(text)")
    }
    func addCustomPhrase(code: String, text: String) {
        guard !code.isEmpty, !text.isEmpty else { return }
        let key = "\(code)|\(text)"
        customEntries.removeAll { $0 == key }
        customEntries.insert(key, at: 0)
        customEntries = Array(customEntries.prefix(100))
        demoted.remove(key)
        persistPersonal()
    }
    func isCustom(code: String, text: String) -> Bool {
        customEntries.contains("\(code)|\(text)")
    }
    var customPhraseEntries: [(code: String, text: String)] {
        customEntries.compactMap { entry in
            let parts = entry.split(separator: "|",
                                    maxSplits: 1)
            guard parts.count == 2 else { return nil }
            return (String(parts[0]), String(parts[1]))
        }
    }

    /// 个人权重：持续加权（计数）× 时间衰减
    /// （半衰期 30 天、下限 15%，长期不点自动
    /// 降权）+ 刚选临时上浮（10 分钟内最高 +110，
    /// 线性退场）。旧数据无时间戳按两周前算。
    private func learnBonus(code: String, text: String)
        -> Double {
        guard Self.learningEnabled else { return 0 }
        let exact = userCounts["\(code)|\(text)"] ?? 0
        let anyCode = userCounts["|\(text)"] ?? 0
        guard exact > 0 || anyCode > 0 else { return 0 }
        let now = Date().timeIntervalSince1970
        let last = userLastUsed["\(code)|\(text)"]
            ?? userLastUsed["|\(text)"] ?? (now - 14 * 86400)
        let ageDays = max(0, (now - last) / 86400)
        let decay = max(0.15, pow(0.5, ageDays / 30))
        var bonus = (min(220, Double(exact) * 45)
            + min(80, Double(anyCode) * 10)) * decay
        let ageSec = now - last
        if exact > 0, ageSec < 600 {
            bonus += 110 * (1 - ageSec / 600)
        }
        return bonus
    }

    /// 分层权重总加成（add() 统一走这里）。
    /// contextNext = 上下文预判的下一词集合。
    private func weightBonus(code: String, text: String,
                             contextNext: Set<String> = [])
        -> Double {
        var bonus = 0.0
        if isPinned(code: code, text: text) { bonus += 1400 }
        if isCustom(code: code, text: text) { bonus += 1200 }
        let personal = learnBonus(code: code, text: text)
        bonus += personal
        if contextNext.contains(text) {
            bonus += 190
        } else if contextNext.contains(where: {
            text.hasPrefix($0) || $0.hasPrefix(text)
        }) {
            bonus += 90
        }
        // 热词：小分、个人词在场不加，永不抢私词。
        if Self.hotwordsEnabled, personal == 0,
           Self.hotWords[text] != nil {
            bonus += 35
        }
        return bonus
    }

    /// 包内本地热词表（text → code）。在线热词
    /// 拉取未接入：无可信免费数据源且键盘扩展
    /// 联网需完全访问；开关只控制这张本地表，
    /// 关后零请求、开也不请求，绝不假装在线。
    static let hotWords: [String: String] = [
        "人工智能": "rengongzhineng", "大模型": "damoxing",
        "直播带货": "zhibodaihuo", "短视频": "duanshipin",
        "新能源": "xinnengyuan", "电动车": "diandongche",
        "折叠屏": "zhedieping", "卫星通信": "weixingtongxin",
        "鸿蒙": "hongmeng", "国补": "guobu",
        "以旧换新": "yijiuhuanxin", "免息分期": "mianxifenqi",
        "快充": "kuaichong", "护眼屏": "huyanping",
        "影像旗舰": "yingxiangqijian",
    ]

    /// 表情联想：编码精确命中才出，沉在词后。
    static let emojiByCode: [String: String] = [
        "nihao": "👋", "xiexie": "🙏", "kaixin": "😄",
        "haochi": "😋", "shengri": "🎂", "ai": "❤️",
        "zan": "👍", "gongxi": "🎉", "wanan": "🌙", "zaoshanghao": "☀️",
        "jiayou": "💪", "hahaha": "😂", "ku": "😭",
        "shengqi": "😡", "huo": "🔥", "hua": "🌹",
        "kafei": "☕", "shouji": "📱", "ok": "👌",
    ]

    // MARK: 通用 DP 最佳路径

    private struct Path {
        var text: String
        var code: String
        var segments: [String]
        var score: Double
        var quality: Int
        var edges: Int
        var wordEdges: Int = 0
        var rareEdges: Int = 0
    }

    /// 在 input 上求覆盖整串的最佳路径；edgesAt 给出
    /// 从位置 i 出发的所有边。无路返回 nil。
    // MARK: 候选缓存（单条，内存友好）
    // SwiftUI body 每次刷新都会多次访问 imeResult
    // （顶栏/候选列/onChange 各算一遍），且每次
    // insertText 触发 textDidChange 又整屏重算。
    // 同输入同上下文直接命中缓存，点候选后的
    // 重绘不再重复跑 DP+前缀扫描。
    private var cachedKey = ""
    private var cachedResult: ImeResult?
    private var cachedAssocKey = ""
    private var cachedAssoc: [String] = []

    private func memo(_ key: String,
                      _ compute: () -> ImeResult)
        -> ImeResult {
        let fullKey = key + "|v\(personalVersion)"
            + "|\(Self.fuzzyEnabled)\(Self.hotwordsEnabled)"
            + "\(Self.emojiAssocEnabled)"
            + "\(Self.learningEnabled)"
        if fullKey == cachedKey, let cachedResult {
            return cachedResult
        }
        let result = compute()
        cachedKey = fullKey
        cachedResult = result
        return result
    }

    private func bestPath(
        length n: Int,
        edgesAt: (Int) -> [Edge]
    ) -> Path? {
        guard n > 0 else { return nil }
        var dp: [Path?] = Array(repeating: nil, count: n + 1)
        dp[0] = Path(text: "", code: "", segments: [],
                     score: 0, quality: 2, edges: 0)
        for i in 0..<n {
            guard let base = dp[i] else { continue }
            for edge in edgesAt(i) where edge.to > i
                && edge.to <= n {
                let candidate = Path(
                    text: base.text + edge.text,
                    code: base.code + edge.code,
                    segments: base.segments + [edge.code],
                    // 每多切一刀扣分，偏好长词整词。
                    score: base.score + edge.score - 15,
                    quality: min(base.quality, edge.quality),
                    edges: base.edges + 1,
                    wordEdges: base.wordEdges
                        + (edge.isWord ? 1 : 0),
                    rareEdges: base.rareEdges
                        + (edge.isRare ? 1 : 0))
                if let existing = dp[edge.to] {
                    if candidate.score > existing.score
                        || (candidate.score == existing.score
                            && candidate.edges < existing.edges) {
                        dp[edge.to] = candidate
                    }
                } else {
                    dp[edge.to] = candidate
                }
            }
        }
        return dp[n]
    }

    /// 把全拼切成音节（简拼首字母用）：DP 求最少
    /// 音节数，同数偏好长音节在前。
    private func segmentSyllables(_ code: String)
        -> [String]? {
        let chars = Array(code)
        let n = chars.count
        var dp: [[String]?] = Array(repeating: nil, count: n + 1)
        dp[0] = []
        for i in 0..<n {
            guard let base = dp[i] else { continue }
            let maxLen = min(6, n - i)
            for len in stride(from: maxLen, through: 1, by: -1) {
                let sub = String(chars[i..<(i + len)])
                guard syllables[sub] != nil else { continue }
                let candidate = base + [sub]
                if let existing = dp[i + len] {
                    if candidate.count < existing.count {
                        dp[i + len] = candidate
                    }
                } else {
                    dp[i + len] = candidate
                }
            }
        }
        return dp[n]
    }

    /// 前缀范围二分：在已排序数组里找 hasPrefix 的段。
    private func prefixRange(
        _ sorted: [String], prefix: String
    ) -> ArraySlice<String> {
        var lo = 0
        var hi = sorted.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if sorted[mid] < prefix { lo = mid + 1 }
            else { hi = mid }
        }
        var end = lo
        while end < sorted.count,
              sorted[end].hasPrefix(prefix) {
            end += 1
        }
        return sorted[lo..<end]
    }

    static func t9Encode(_ pinyin: String) -> String {
        var out = ""
        for ch in pinyin {
            switch ch {
            case "a", "b", "c": out += "2"
            case "d", "e", "f": out += "3"
            case "g", "h", "i": out += "4"
            case "j", "k", "l": out += "5"
            case "m", "n", "o": out += "6"
            case "p", "q", "r", "s": out += "7"
            case "t", "u", "v": out += "8"
            case "w", "x", "y", "z": out += "9"
            default: break
            }
        }
        return out
    }

    // MARK: 拼音候选

    func pinyinCandidates(for rawInput: String,
                          context: String = "") -> ImeResult {
        return memo("py|" + rawInput + "|" + context) {
            pinyinCandidatesImpl(for: rawInput, context: context)
        }
    }

    private func pinyinCandidatesImpl(for rawInput: String,
                          context: String = "") -> ImeResult {
        let input = rawInput.lowercased()
            .filter { $0.isLetter }
        guard !input.isEmpty else { return ImeResult() }
        let chars = Array(input)
        let n = chars.count
        var pool: [ImeCandidate] = []
        // 上下文预判：已输入文字 → 下一词集合，
        // 命中候选加权（低于个人词、高于常用词）。
        let contextNext = context.isEmpty ? Set<String>()
            : Set(nextWordAssociations(context: context))

        func add(_ text: String, consumed: Int, code: String,
                 kind: ImeCandidate.Kind, score: Double) {
            guard !text.isEmpty, consumed > 0 else { return }
            pool.append(ImeCandidate(
                text: text, consumed: consumed, code: code,
                kind: kind,
                score: score + weightBonus(
                        code: code, text: text,
                        contextNext: contextNext)
                    + (Self.commonWords.contains(text)
                        ? (kind == .prediction ? 25
                           : kind == .initials ? 0 : 45)
                        : 0)))
        }

        // 0) 自定义短语：精确编码最高优先，未打完
        //    前缀联想，分段（输入已越过短语编码）也出。
        for entry in customPhraseEntries {
            if entry.code == input {
                add(entry.text, consumed: n, code: entry.code,
                    kind: .custom, score: 800)
            } else if entry.code.hasPrefix(input), n >= 2 {
                add(entry.text, consumed: n, code: entry.code,
                    kind: .custom, score: 660)
            } else if input.hasPrefix(entry.code),
                      entry.code.count >= 2 {
                add(entry.text, consumed: entry.code.count,
                    code: entry.code, kind: .custom,
                    score: 700)
            }
        }
        // 热词（本地表，开关控制）：精确/前缀小分出，
        // 分数上限低于精确词与个人词，不抢私词。
        if Self.hotwordsEnabled, n >= 2 {
            for (text, code) in Self.hotWords {
                if code == input {
                    add(text, consumed: n, code: code,
                        kind: .hotword, score: 600)
                } else if code.hasPrefix(input) {
                    add(text, consumed: n, code: code,
                        kind: .hotword, score: 545)
                }
            }
        }
        // 表情联想：编码打完才出，沉在词候选之后。
        if Self.emojiAssocEnabled,
           let emoji = Self.emojiByCode[input] {
            add(emoji, consumed: n, code: input,
                kind: .emoji, score: 585)
        }

        // 1) 整句最佳路径（DP 切分）。
        // 两遍 DP：先只用精确边（词/音节），有整句
        // 路径就不用简拼/尾音节边抢切分；没有才放开
        // 简拼与尾音节（nhma、nihaom）。
        let path = bestPath(length: n) { i in
            pinyinEdges(chars: chars, from: i)
                .filter { $0.quality == 2 }
        } ?? bestPath(length: n) { i in
            pinyinEdges(chars: chars, from: i)
        }
        if let path {
            // 多段整句置首；单段/短串不给加成，避免
            // 64→哦个 这类拼凑抢单字候选。
            // 拼凑句（你哈/你嘎：无词边且含生僻字）
            // 不给整句加成，让联想（你好）靠前。
            let solid = path.wordEdges > 0
                || path.rareEdges == 0
            let bonus: Double = path.edges > 1 && n >= 4
                ? (path.quality == 2
                   ? (solid ? 1000 : 300)
                   : path.quality == 1 ? 420 : 200)
                : 0
            add(path.text, consumed: n, code: path.code,
                kind: path.edges > 1 ? .sentence : .word,
                score: bonus + path.score)
            // 尾部联想：你好→你好吗/呀、谢谢→谢谢你。
            if path.quality == 2,
               let tails = Self.associations[path.text] {
                for (i, tail) in tails.enumerated() {
                    add(path.text + tail, consumed: n,
                        code: path.code, kind: .prediction,
                        score: 460 - Double(i) * 10)
                }
            }
            // 整句预测补全：整句 + bigram 下一词
            // （我想买→我想买手机类），沉在整句之后。
            if path.quality == 2 {
                for (i, next) in nextWordAssociations(
                    context: path.text).prefix(3).enumerated() {
                    add(path.text + next, consumed: n,
                        code: path.code, kind: .prediction,
                        score: 475 - Double(i) * 10)
                }
            }
        }

        // 2) 前缀段精确候选：先选前面一段，剩余组字
        //    继续出候选（长句分段上屏的核心）。
        for j in stride(from: n, through: 1, by: -1) {
            let sub = String(chars[0..<j])
            if let entries = wordDict[sub] {
                for e in entries.prefix(4) {
                    // 整串打完的词最高；分段词次之。
                    // 单音节码的词（xian→西安）沉到单字
                    // 后，先/线靠前（微信习惯）。
                    let syllableWord = syllables[sub] != nil
                        && e.text.count > 1
                    add(e.text, consumed: j, code: sub,
                        kind: .word,
                        score: syllableWord
                            ? 635 + Double(e.freq) * 0.2
                            : j == n
                            ? 720 + Double(e.freq)
                            : 520 + Double(j) * 8
                                + Double(e.freq) * 0.5)
                }
            }
            if let syllableChars = syllables[sub] {
                let limit = j == n ? 10 : 3
                for (rank, ch) in syllableChars
                    .prefix(limit).enumerated() {
                    add(String(ch), consumed: j, code: sub,
                        kind: .char,
                        score: j == n
                            ? 660 - Double(rank) * 10
                                - Double(charRank(ch)) * 0.01
                            : 470 + Double(j) * 8
                                - Double(rank) * 6
                                - Double(charRank(ch)) * 0.05)
                }
            }
        }

        // 3) 词组前缀联想（还没打完：rongy→荣耀）。
        // 只差 1–2 字母或尾音节未打完时靠前；
        // 已打完短词时沉底，不抢首选（wo→我，
        // 不是我们；xie→谢，不是谢谢）。
        if n >= 2 {
            let exactDone = path?.quality == 2
            // 限量扫描：短前缀（如 ni）命中的编码有
            // 几百个，旧版全量塞进 pool 再排序，
            // 每敲一键分配几百个候选。只看前 64 个。
            for code in prefixRange(sortedWordCodes,
                                    prefix: input)
                .prefix(64)
            where code != input {
                let extra = code.count - n
                // 已打完音节/词（xie/ni/wo）时联想沉底，
                // 单字/整词首选不被鞋子/你去抢（微信习惯）。
                let base: Double = exactDone
                    ? 585 - Double(extra) * 15
                    : extra <= 2
                    ? 640 - Double(extra) * 20
                    : 610 - Double(extra) * 10
                for e in (wordDict[code] ?? []).prefix(2) {
                    add(e.text, consumed: n, code: code,
                        kind: .prediction,
                        score: base + Double(e.freq) * 0.3)
                }
            }
        }

        // 4) 简拼（nh→你好、rysj→荣耀手机）+ 简拼联想。
        // 输入本身像拼音音节/未打完音节（zh/da）时
        // 简拼沉底，这/中/大等单字靠前（微信习惯）。
        if n >= 2 {
            let pinyinLike = syllables[input] != nil
                || syllables.keys.contains {
                    $0.hasPrefix(input) && $0 != input
                }
            let iniBase: Double = pinyinLike ? 565 : 615
            for item in (initialsIndex[input] ?? []).prefix(6) {
                add(item.text, consumed: n, code: item.code,
                    kind: .initials,
                    score: iniBase + Double(item.freq) * 0.3)
            }
            if initialsIndex[input] == nil {
                for key in prefixRange(sortedInitials,
                                       prefix: input)
                where key != input {
                    for item in (initialsIndex[key] ?? [])
                        .prefix(2) {
                        add(item.text, consumed: n,
                            code: item.code, kind: .initials,
                            score: 600
                                - Double(key.count - n) * 15
                                + Double(item.freq) * 0.3)
                    }
                }
            }
        }

        // 5) 整串是未打完音节（hon→红、zh→这/中）：
        //    给该音节族的常用字。
        if syllables[input] == nil, n >= 2 {
            var seen = Set<Character>()
            let matches = syllables.keys
                .filter { $0.hasPrefix(input) }
                .sorted {
                    charRank(firstChar(of: $0))
                        < charRank(firstChar(of: $1))
                }
            var order = 0
            for syllable in matches.prefix(8) {
                for (idx, ch) in (syllables[syllable] ?? "")
                    .prefix(2).enumerated()
                where seen.insert(ch).inserted {
                    // 每音节首字高分（zh→这/中/之，
                    // hon→红在宏前），次字沉底。
                    add(String(ch), consumed: n, code: syllable,
                        kind: .char,
                        score: idx == 0
                            ? 650 - Double(order) * 8
                            : 590 - Double(order) * 5)
                }
                order += 1
            }
        }

        // 6) 短输入快捷：单字母常用字（w→我）、
        // ok→OK，靠前但不压过整词。
        if n == 1, let ch = Self.initialChars[chars[0]] {
            add(String(ch), consumed: 1, code: input,
                kind: .char, score: 680)
        }
        if input == "ok" {
            add("OK", consumed: 2, code: "ok",
                kind: .english, score: 695)
        }

        // 7) 兜底：组字串本身，永远能上屏。
        add(input, consumed: n, code: input,
            kind: .raw, score: -100)

        let base = finalize(pool)
        // 模糊拼音（开关）：平翘舌/前后鼻音等近音
        // 变体命中词库才出，分数低于精确匹配；
        // 关开关后完全不生成。纠错里的近音替换
        // 同样受此开关控制，邻键/漏多字母纠错常开。
        var withFuzzy = base
        // 已精确命中高频词（nihao→你好）时不再出
        // 模糊候选，避免里好类噪声污染候选栏。
        let exactHighFreq = (wordDict[input] ?? [])
            .contains { $0.freq >= 88 }
        if Self.fuzzyEnabled, !exactHighFreq {
            let existing = Set(base.map(\.text))
            var fuzzy: [ImeCandidate] = []
            for variant in fuzzyVariants(of: input)
            where variant != input {
                // 单音节模糊（fen→风、feng→分）：
                // 变体音节常用字低分出。
                if let chars = syllables[variant] {
                    for (rank, ch) in chars.prefix(3)
                        .enumerated()
                    where !existing.contains(String(ch))
                        && !isDemoted(code: variant,
                                      text: String(ch)) {
                        fuzzy.append(ImeCandidate(
                            text: String(ch), consumed: n,
                            code: variant, kind: .correction,
                            score: 595 - Double(rank) * 8
                                + weightBonus(
                                    code: variant,
                                    text: String(ch),
                                    contextNext: contextNext)))
                    }
                }
                for e in (wordDict[variant] ?? []).prefix(2)
                where !existing.contains(e.text)
                    && !isDemoted(code: variant, text: e.text) {
                    fuzzy.append(ImeCandidate(
                        text: e.text, consumed: n,
                        code: variant, kind: .correction,
                        score: 600 + Double(e.freq) * 0.3
                            + weightBonus(code: variant,
                                          text: e.text,
                                          contextNext: contextNext)))
                }
            }
            if !fuzzy.isEmpty {
                withFuzzy = finalize(base + fuzzy)
            }
        }
        // 模糊候选里的常用词（zongguo 的中国）仍可
        // 被纠错置首，不因已出现就排除。
        let corrections = correctionCandidates(
            for: input,
            existing: Set(withFuzzy
                .filter { $0.kind != .correction }
                .map(\.text)))
        var merged = withFuzzy
        if !corrections.isEmpty {
            // 纠正出常用词（zongguo→中国）时置首；
            // 否则紧随首选，不喧宾夺主。
            let at = corrections.first.map {
                Self.commonWords.contains($0.text)
            } == true ? 0 : min(1, merged.count)
            let corrTexts = Set(corrections.map(\.text))
            merged.removeAll { corrTexts.contains($0.text) }
            merged.insert(contentsOf: corrections,
                          at: min(at, merged.count))
        }
        return ImeResult(
            candidates: Array(merged.prefix(24)),
            segmented: segmentedDisplay(input: input,
                                        path: path))
    }

    private func pinyinEdges(chars: [Character], from i: Int)
        -> [Edge] {
        let n = chars.count
        var edges: [Edge] = []
        let maxLen = min(14, n - i)
        for len in 1...maxLen {
            let sub = String(chars[i..<(i + len)])
            if let entries = wordDict[sub] {
                for e in entries.prefix(3) {
                    edges.append(Edge(
                        to: i + len, text: e.text, code: sub,
                        score: 40 + Double(len) * 10
                            + Double(e.freq) * 0.6
                            + learnBonus(code: sub, text: e.text),
                        quality: 2, isWord: true))
                }
            }
            if let syllableChars = syllables[sub] {
                for (rank, ch) in syllableChars
                    .prefix(3).enumerated() {
                    edges.append(Edge(
                        to: i + len, text: String(ch), code: sub,
                        score: 10 + Double(len) * 10
                            - Double(rank) * 9
                            - Double(charRank(ch)) * 0.15
                            + learnBonus(code: sub,
                                         text: String(ch)),
                        quality: 2,
                        isRare: charRank(ch) >= 450))
                }
            }
            // 简拼边：nh 这类首字母段也能进整句路径
            // （nhma→你好吗）。
            if len >= 2, len <= 6,
               let items = initialsIndex[sub] {
                for item in items.prefix(2) {
                    edges.append(Edge(
                        to: i + len, text: item.text,
                        code: item.code,
                        score: Double(len) * 10
                            + Double(item.freq) * 0.4
                            + learnBonus(code: item.code,
                                         text: item.text),
                        quality: 0, isWord: true))
                }
            }
        }
        // 尾音节边：剩余串是某音节前缀（nihaom 的 m、
        // rongy 的 y），用该音节族最常用字补位，
        // 整句路径不断。
        let rest = String(chars[i..<n])
        if syllables[rest] == nil, rest.count <= 5 {
            // 单字母尾巴用口语续接字（m→吗、b→吧、
            // l→了）；多字母选最短匹配音节的常用字
            // （hon→红、zhon→中）。
            var tailChar: Character?
            if rest.count == 1,
               let mapped = Self.tailChars[chars[i]] {
                tailChar = mapped
            } else {
                let matches = syllables.keys
                    .filter { $0.hasPrefix(rest) }
                    .sorted {
                        if $0.count != $1.count {
                            return $0.count < $1.count
                        }
                        return charRank(firstChar(of: $0))
                            < charRank(firstChar(of: $1))
                    }
                if let best = matches.first {
                    tailChar = firstChar(of: best)
                }
            }
            if let ch = tailChar {
                edges.append(Edge(
                    to: n, text: String(ch), code: rest,
                    score: -10 - Double(charRank(ch)) * 0.05,
                    quality: 1))
            }
        }
        // 单字母首字母字边（w→我、n→你）：简拼长句
        // 兜底，权重最低，不抢正常切分。
        if let ch = Self.initialChars[chars[i]] {
            edges.append(Edge(
                to: i + 1, text: String(ch),
                code: String(chars[i]), score: -25, quality: 0))
        }
        return edges
    }

    private func segmentedDisplay(input: String, path: Path?)
        -> String {
        // zh 这类未打完音节：显示原串，不显示简拼
        // 路径的拼音（zui'hou 会误导）。
        if let path, path.quality == 0,
           syllables.keys.contains(where: {
               $0.hasPrefix(input)
           }) {
            return input
        }
        if let path {
            let expanded = expandSegments(path.segments)
            if expanded.count > 1 {
                return expanded.joined(separator: "'")
            }
        }
        if let parts = segmentSyllables(input), parts.count > 1 {
            return parts.joined(separator: "'")
        }
        return input
    }

    /// 词段再展开成音节显示（nihao→ni'hao）。
    private func expandSegments(_ segments: [String])
        -> [String] {
        segments.flatMap { segment in
            segmentSyllables(segment) ?? [segment]
        }
    }

    // MARK: T9 候选（数字编码 DP 切分）

    func t9Candidates(for rawDigits: String,
                      syllableFilter: String? = nil,
                      context: String = "")
        -> ImeResult {
        return memo("t9|" + rawDigits + "|" + (syllableFilter ?? "") + "|" + context) {
            t9CandidatesImpl(for: rawDigits,
                             syllableFilter: syllableFilter,
                             context: context)
        }
    }

    private func t9CandidatesImpl(for rawDigits: String,
                      syllableFilter: String? = nil,
                      context: String = "")
        -> ImeResult {
        let digits = rawDigits.filter { ("2"..."9").contains($0) }
        guard !digits.isEmpty else { return ImeResult() }
        let chars = Array(digits)
        let n = chars.count
        var pool: [ImeCandidate] = []
        let contextNext = context.isEmpty ? Set<String>()
            : Set(nextWordAssociations(context: context))

        func add(_ text: String, consumed: Int, code: String,
                 kind: ImeCandidate.Kind, score: Double) {
            guard !text.isEmpty, consumed > 0 else { return }
            pool.append(ImeCandidate(
                text: text, consumed: consumed, code: code,
                kind: kind,
                score: score + weightBonus(
                        code: code, text: text,
                        contextNext: contextNext)
                    + (Self.commonWords.contains(text)
                        ? (kind == .prediction ? 25
                           : kind == .initials ? 0 : 45)
                        : 0)))
        }

        // 自定义短语 / 热词 / 表情（数字编码匹配，
        // 优先级与拼音一致：自定义最高、热词最低）。
        for entry in customPhraseEntries {
            let digitsCode = Self.t9Encode(entry.code)
            if digitsCode == digits {
                add(entry.text, consumed: n, code: entry.code,
                    kind: .custom, score: 800)
            } else if digitsCode.hasPrefix(digits), n >= 3 {
                add(entry.text, consumed: n, code: entry.code,
                    kind: .custom, score: 660)
            }
        }
        if Self.hotwordsEnabled, n >= 3 {
            for (text, code) in Self.hotWords
            where Self.t9Encode(code) == digits {
                add(text, consumed: n, code: code,
                    kind: .hotword, score: 600)
            }
        }
        if Self.emojiAssocEnabled {
            for (code, emoji) in Self.emojiByCode
            where Self.t9Encode(code) == digits {
                add(emoji, consumed: n, code: code,
                    kind: .emoji, score: 585)
            }
        }

        // 1) 整句最佳路径：6442662→你好吗。
        let path = bestPath(length: n) { i in
            t9Edges(chars: chars, from: i)
                .filter { $0.quality == 2 }
        } ?? bestPath(length: n) { i in
            t9Edges(chars: chars, from: i)
        }
        if let path {
            let solid = path.wordEdges > 0
                || path.rareEdges == 0
            let bonus: Double = path.edges > 1 && n >= 4
                ? (path.quality == 2
                   ? (solid ? 1000 : 300) : 420) : 0
            add(path.text, consumed: n, code: path.code,
                kind: path.edges > 1 ? .sentence : .word,
                score: bonus + path.score)
            if path.quality == 2,
               let tails = Self.associations[path.text] {
                for (i, tail) in tails.enumerated() {
                    add(path.text + tail, consumed: n,
                        code: path.code, kind: .prediction,
                        score: 460 - Double(i) * 10)
                }
            }
        }

        // 2) 前缀段精确候选（分段上屏）。
        for j in stride(from: n, through: 1, by: -1) {
            let sub = String(chars[0..<j])
            for item in (t9WordIndex[sub] ?? []).prefix(5) {
                add(item.text, consumed: j, code: item.code,
                    kind: .word,
                    score: j == n
                        ? 720 + Double(item.freq)
                        : 520 + Double(j) * 8
                            + Double(item.freq) * 0.5)
            }
            for syllable in (t9SyllableIndex[sub] ?? [])
                .prefix(4) {
                for (rank, ch) in (syllables[syllable] ?? "")
                    .prefix(j == n ? 6 : 2).enumerated() {
                    add(String(ch), consumed: j, code: syllable,
                        kind: .char,
                        score: j == n
                            ? 660 - Double(rank) * 10
                                - Double(charRank(ch)) * 0.01
                            : 470 + Double(j) * 8
                                - Double(rank) * 6
                                - Double(charRank(ch)) * 0.05)
                }
            }
        }

        // 3) 词组前缀联想（数字还没打完：6442→你好）。
        // 差 1–2 位靠前；差得多沉底不抢已打完的词。
        if n >= 2 {
            // 同拼音：64 这类短数字前缀命中上千编码，
            // 必须限量，否则 pool 爆炸。
            for digitsCode in prefixRange(sortedT9Codes,
                                          prefix: digits)
                .prefix(64)
            where digitsCode != digits {
                let extra = digitsCode.count - n
                let base: Double = extra <= 2
                    ? 640 - Double(extra) * 20
                    : 450 - Double(extra) * 8
                for item in (t9WordIndex[digitsCode] ?? [])
                    .prefix(2) {
                    add(item.text, consumed: n, code: item.code,
                        kind: .prediction,
                        score: base + Double(item.freq) * 0.3)
                }
            }
        }

        // 4) T9 简拼（94→中国、66→你们、64→你好）
        // 与单数字常用字（9→我，与安卓一致）。
        if n >= 2 {
            for item in (t9InitialsIndex[digits] ?? [])
                .filter({ $0.freq >= 75 }).prefix(6) {
                add(item.text, consumed: n, code: item.code,
                    kind: .initials,
                    score: 655 + Double(item.freq) * 0.35)
            }
        }
        if n == 1 {
            // 9 键首选我（wxyz），其余键给最常用字。
            let first: [Character: Character] = [
                "2": "啊", "3": "的", "4": "个",
                "5": "了", "6": "你", "7": "是",
                "8": "他", "9": "我",
            ]
            if let ch = first[chars[0]] {
                add(String(ch), consumed: 1,
                    code: String(chars[0]), kind: .char,
                    score: 680)
            }
        }

        // 5) 九宫格英文快捷：65→OK 靠前。
        if digits == "65" {
            add("OK", consumed: 2, code: "ok",
                kind: .english, score: 695)
        }

        // 6) 兜底数字串本身。
        add(digits, consumed: n, code: digits,
            kind: .raw, score: -100)

        var candidates = finalize(pool)
        // 拼音筛选：只留首段音节匹配的候选（兜底保留）。
        if let filter = syllableFilter, !filter.isEmpty {
            let filtered = candidates.filter {
                $0.kind == .raw || $0.code.hasPrefix(filter)
            }
            if filtered.count > 1 { candidates = filtered }
        }

        return ImeResult(
            candidates: candidates,
            segmented: path.map {
                expandSegments($0.segments)
                    .joined(separator: "'")
            } ?? digits,
            syllableOptions: t9SyllableOptions(digits: digits))
    }

    private func t9Edges(chars: [Character], from i: Int)
        -> [Edge] {
        let n = chars.count
        var edges: [Edge] = []
        let maxLen = min(16, n - i)
        for len in 1...maxLen {
            let sub = String(chars[i..<(i + len)])
            for item in (t9WordIndex[sub] ?? []).prefix(3) {
                edges.append(Edge(
                    to: i + len, text: item.text, code: item.code,
                    score: 40 + Double(len) * 10
                        + Double(item.freq) * 0.6
                        + learnBonus(code: item.code,
                                     text: item.text),
                    quality: 2, isWord: true))
            }
            for syllable in (t9SyllableIndex[sub] ?? [])
                .prefix(3) {
                if let ch = firstChar(of: syllable) {
                    edges.append(Edge(
                        to: i + len, text: String(ch),
                        code: syllable,
                        score: 10 + Double(len) * 10
                            - Double(charRank(ch)) * 0.15
                            + learnBonus(code: syllable,
                                         text: String(ch)),
                        quality: 2,
                        isRare: charRank(ch) >= 450))
                }
            }
        }
        // 尾段边：剩余数字是某音节编码前缀。
        let rest = String(chars[i..<n])
        if t9SyllableIndex[rest] == nil, rest.count <= 5 {
            var bestSyllable: String?
            var bestRank = Int.max
            for (code, syllableList) in t9SyllableIndex
            where code.hasPrefix(rest) {
                for syllable in syllableList {
                    let rank = charRank(firstChar(of: syllable))
                    if rank < bestRank {
                        bestRank = rank
                        bestSyllable = syllable
                    }
                }
            }
            if let syllable = bestSyllable,
               let ch = firstChar(of: syllable) {
                edges.append(Edge(
                    to: n, text: String(ch), code: syllable,
                    score: -10 - Double(bestRank) * 0.05,
                    quality: 1))
            }
        }
        return edges
    }

    /// T9 首段拼音筛选选项：编码是数字串前缀的音节
    /// （64426 → ni / mi），按常用度排。
    private func t9SyllableOptions(digits: String) -> [String] {
        guard digits.count >= 3 else { return [] }
        var options: [String] = []
        for (code, syllableList) in t9SyllableIndex
        where code.count >= 2 && code.count < digits.count
            && digits.hasPrefix(code) {
            options.append(contentsOf: syllableList)
        }
        options.sort {
            charRank(firstChar(of: $0))
                < charRank(firstChar(of: $1))
        }
        return Array(options.prefix(8))
    }

    // MARK: 英文候选

    func englishCandidates(for word: String,
                           context: String = "") -> [ImeCandidate] {
        let key = word.lowercased()
        guard key.count >= 2 else { return [] }
        var out: [ImeCandidate] = []
        var seen = Set<String>()
        let contextNext = context.isEmpty ? Set<String>()
            : Set(nextWordAssociations(context: context))
        if key == "ok" {
            seen.insert("OK")
            out.append(ImeCandidate(
                text: "OK", consumed: word.count, code: "ok",
                kind: .english, score: 300))
        }
        // 前缀联想（常用词表顺序即词频）。
        for w in PinyinLexicon.englishWords
        where w.hasPrefix(key) && w != key
            && seen.insert(w).inserted {
            out.append(ImeCandidate(
                text: w, consumed: word.count, code: w,
                kind: .english, score: 200 - Double(out.count)
                    + weightBonus(code: w, text: w,
                                  contextNext: contextNext)))
            if out.count >= 6 { break }
        }
        // 拼写纠错：编辑距离 1（短词）/ 2（长词），
        // 含邻键替换与字母换位，常用词优先。
        if PinyinLexicon.englishWordSet.contains(key) == false {
            let limit = key.count >= 6 ? 2 : 1
            var fixes: [(String, Int, Int)] = []
            for (rank, w) in PinyinLexicon.englishWords
                .enumerated()
            where abs(w.count - key.count) <= limit
                && !seen.contains(w) {
                let d = Self.editDistance(key, w, cap: limit)
                if d <= limit { fixes.append((w, d, rank)) }
            }
            fixes.sort {
                if $0.1 != $1.1 { return $0.1 < $1.1 }
                return $0.2 < $1.2
            }
            for fix in fixes.prefix(4) {
                seen.insert(fix.0)
                out.append(ImeCandidate(
                    text: fix.0, consumed: word.count,
                    code: fix.0, kind: .correction,
                    score: 190 - Double(fix.1) * 10))
            }
        }
        if out.isEmpty {
            out.append(ImeCandidate(
                text: key, consumed: word.count, code: key,
                kind: .raw, score: -100))
        }
        // 个人/置顶权重可能改变顺序，OK 快捷仍靠前
        // （300 分基础高于联想 200+权重上限内）。
        return out.sorted { $0.score > $1.score }
    }

    static func editDistance(_ a: String, _ b: String,
                             cap: Int) -> Int {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > cap { return cap + 1 }
        var prevPrev: [Int] = []
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...max(1, x.count) where !x.isEmpty {
            cur[0] = i
            var rowMin = cur[0]
            for j in 1...max(1, y.count) where !y.isEmpty {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1,
                             prev[j - 1] + cost)
                // 相邻换位（teh→the）算 1。
                if i > 1, j > 1, x[i - 1] == y[j - 2],
                   x[i - 2] == y[j - 1] {
                    cur[j] = min(cur[j], prevPrev[j - 2] + 1)
                }
                rowMin = min(rowMin, cur[j])
            }
            if rowMin > cap { return cap + 1 }
            prevPrev = prev
            swap(&prev, &cur)
        }
        return prev[y.count]
    }

    // MARK: 本地纠错（拼音近音 / 盲打邻键 / 漏多字母）

    /// 近音混淆对（双向）。
    static let confusions: [(String, String)] = [
        ("zh", "z"), ("ch", "c"), ("sh", "s"),
        ("n", "l"), ("r", "l"), ("f", "h"),
        ("an", "ang"), ("en", "eng"), ("in", "ing"),
        ("ian", "iang"), ("uan", "uang"),
        ("ü", "u"), ("v", "u"), ("ue", "ue"),
        ("ai", "ei"), ("ao", "ou"), ("ie", "ei"),
        ("ui", "iu"), ("un", "uen"), ("ong", "iong"),
        ("k", "g"), ("t", "d"), ("p", "b"), ("q", "j"),
        ("x", "s"), ("m", "n"),
    ]

    /// QWERTY 相邻键（盲打误触）。
    static let neighbors: [Character: String] = [
        "q": "wa", "w": "qeas", "e": "wrsd", "r": "etdf",
        "t": "ryfg", "y": "tugh", "u": "yijh", "i": "uojk",
        "o": "ipkl", "p": "ol", "a": "qwsz", "s": "awedxz",
        "d": "serfcx", "f": "drtgcv", "g": "ftyhvb",
        "h": "gyujnb", "j": "huiknm", "k": "jiolm",
        "l": "kop", "z": "asx", "x": "zsdc", "c": "xdfv",
        "v": "cfgb", "b": "vghn", "n": "bhjm", "m": "njk",
    ]

    /// 生成纠正候选：变体串命中词库/整句路径才给，
    /// 按改动代价 + 词频排序，最多 3 个。
    private func correctionCandidates(
        for input: String, existing: Set<String>
    ) -> [ImeCandidate] {
        guard input.count >= 3, input.count <= 24 else {
            return []
        }
        // 已是正确词/音节时不给纠错噪声
        // （nihao 不该出现里好/你后，xie 不该
        // 出现四饿）。
        if wordDict[input] != nil
            || syllables[input] != nil {
            return []
        }
        var variants: [String: Int] = [:] // 变体→代价
        func offer(_ v: String, _ cost: Int) {
            guard v != input, v.count >= 2 else { return }
            if let old = variants[v], old <= cost { return }
            variants[v] = cost
        }
        // 近音混淆替换（每处一改，模糊音开关控制）。
        for (a, b) in Self.confusions
        where a != b && Self.fuzzyEnabled {
            for (from, to) in [(a, b), (b, a)] {
                var search = input.startIndex
                while let range = input.range(
                    of: from, range: search..<input.endIndex) {
                    var v = input
                    v.replaceSubrange(range, with: to)
                    offer(v, 1)
                    search = range.upperBound
                }
            }
        }
        let chars = Array(input)
        // 盲打邻键替换。
        for i in chars.indices {
            for nb in Self.neighbors[chars[i]] ?? "" {
                var v = chars; v[i] = nb
                offer(String(v), 2)
            }
        }
        // 重复字母折叠（nihaoo→nihao）。
        for i in 1..<chars.count where chars[i] == chars[i - 1] {
            var v = chars; v.remove(at: i)
            offer(String(v), 1)
        }
        // 删一字母（多打）/ 换位（打反）。
        for i in chars.indices {
            var v = chars; v.remove(at: i)
            offer(String(v), 2)
            if i + 1 < chars.count {
                var w = chars; w.swapAt(i, i + 1)
                offer(String(w), 2)
            }
        }
        // 漏一字母（只补元音与常见声母尾，控量）。
        if input.count <= 12 {
            for i in 0...chars.count {
                for ch in "aeiounlghr" {
                    var v = chars; v.insert(ch, at: i)
                    offer(String(v), 3)
                }
            }
        }
        var found: [(text: String, code: String,
                     cost: Int, freq: Int)] = []
        var seenText = existing
        for (variant, cost) in variants {
            if let entries = wordDict[variant] {
                for e in entries.prefix(2)
                where seenText.insert(e.text).inserted {
                    found.append((e.text, variant, cost, e.freq))
                }
            } else if cost <= 2, variant.count <= 16,
                      let path = bestPath(
                        length: variant.count, edgesAt: { i in
                            pinyinEdges(
                                chars: Array(variant), from: i)
                                .filter { $0.quality == 2 }
                        }),
                      path.edges > 1,
                      // 整句纠错只留含常用词的，
                      // 拼凑句（四饿/里好）不展示。
                      Self.commonWords.contains(path.text)
                        || Self.commonWords.contains(
                            where: {
                                $0.count >= 2
                                    && path.text.contains($0)
                            }),
                      seenText.insert(path.text).inserted {
                found.append((path.text, variant, cost, 50))
            }
        }
        found.sort {
            if $0.cost != $1.cost { return $0.cost < $1.cost }
            let b0 = Self.commonWords.contains($0.text) ? 45 : 0
            let b1 = Self.commonWords.contains($1.text) ? 45 : 0
            return $0.freq + b0 > $1.freq + b1
        }
        return found.prefix(3).map {
            ImeCandidate(text: $0.text, consumed: input.count,
                         code: $0.code, kind: .correction,
                         score: 900 - Double($0.cost) * 10
                             + learnBonus(code: $0.code,
                                          text: $0.text))
        }
    }

    /// 模糊音变体：每处近音混淆改一处（平翘舌
    /// zh/z、ch/c、sh/s，前后鼻音 an/ang、en/eng、
    /// in/ing，n/l、f/h 等，见 confusions 表）。
    private func fuzzyVariants(of input: String) -> [String] {
        var out: [String] = []
        var seen: Set<String> = [input]
        for (a, b) in Self.confusions where a != b {
            for (from, to) in [(a, b), (b, a)] {
                var search = input.startIndex
                while let range = input.range(
                    of: from, range: search..<input.endIndex) {
                    var v = input
                    v.replaceSubrange(range, with: to)
                    if seen.insert(v).inserted { out.append(v) }
                    search = range.upperBound
                }
            }
        }
        return out
    }

    // MARK: 上下文联想（bigram 常用搭配）

    /// 已上屏前文 → 下一词联想（最长后缀匹配）。
    func nextWordAssociations(context: String) -> [String] {
        let cacheKey = context + "|v\(personalVersion)"
        if cacheKey == cachedAssocKey { return cachedAssoc }
        let result = nextWordAssociationsImpl(context: context)
        cachedAssocKey = cacheKey
        cachedAssoc = result
        return result
    }

    private func nextWordAssociationsImpl(
        context: String) -> [String] {
        let tail = String(context.suffix(8))
        guard !tail.isEmpty else { return [] }
        func unique(_ list: [String]) -> [String] {
            var seen = Set<String>()
            return list.filter { seen.insert($0).inserted }
        }
        // 个人 bigram 优先于通用搭配（私词不被抢）。
        var personal: [(String, Int)] = []
        for len in stride(from: min(4, tail.count),
                          through: 1, by: -1) {
            let prefix = String(tail.suffix(len)) + "|"
            for (key, count) in personalBigrams
            where key.hasPrefix(prefix) {
                personal.append(
                    (String(key.dropFirst(prefix.count)), count))
            }
            if !personal.isEmpty { break }
        }
        let personalNext = unique(personal
            .sorted { $0.1 > $1.1 }.map(\.0))
        if !personalNext.isEmpty {
            // 个人联想在前，通用搭配补位。
            for len in stride(from: min(4, tail.count),
                              through: 1, by: -1) {
                let key = String(tail.suffix(len))
                if let next = Self.bigrams[key] {
                    return unique(personalNext + next)
                }
            }
            return personalNext
        }
        for len in stride(from: min(4, tail.count),
                          through: 1, by: -1) {
            let key = String(tail.suffix(len))
            if let next = Self.bigrams[key] {
                return unique(next)
            }
            if len == 1, let tails = Self.associations[key] {
                return unique(tails)
            }
        }
        // 整词尾部联想（你好→吗）。
        for (word, tails) in Self.associations
        where tail.hasSuffix(word) {
            return unique(tails)
        }
        return []
    }

    static let bigrams: [String: [String]] = [
        "我想": ["买", "问一下", "了解一下", "去"],
        "我要": ["买", "一个", "这个"],
        "你好": ["吗", "呀", "，请问"],
        "请问": ["多少钱", "有现货吗", "怎么卖"],
        "多少钱": ["？", "一台", "能优惠吗"],
        "荣耀": ["手机", "平板", "手表", "耳机"],
        "手机": ["壳", "膜", "多少钱", "有现货吗"],
        "国补": ["后多少钱", "需要什么资料", "怎么操作"],
        "以旧换新": ["能抵多少", "怎么操作"],
        "优惠": ["多少", "价", "券", "活动"],
        "价格": ["多少", "能再优惠吗", "很划算"],
        "库存": ["还有吗", "充足", "不多"],
        "现货": ["吗", "充足", "今天能拿"],
        "分期": ["免息", "多少钱一个月", "首付多少"],
        "微信": ["号", "支付", "加一下"],
        "电话": ["号码", "联系"],
        "地址": ["在哪里", "发我一下"],
        "谢谢": ["你", "您", "老板"],
        "麻烦": ["你了", "帮我看一下"],
        "稍等": ["一下", "我查一下"],
        "马上": ["到", "来", "帮您查"],
        "今天": ["能拿吗", "晚上", "下午"],
        "明天": ["见", "早上", "到货"],
        "可以": ["吗", "的", "优惠吗"],
        "没问题": ["，包在我身上"],
        "好的": ["，收到", "，谢谢"],
        "我": ["想", "是", "们", "觉得", "需要"],
        "你": ["好", "们", "是", "觉得"],
        "这个": ["多少钱", "有优惠吗", "怎么样"],
        "那个": ["多少钱", "还有吗"],
        "怎么": ["样", "办", "卖", "操作"],
        "什么": ["时候", "意思", "价格", "配置"],
        "有没有": ["现货", "优惠", "库存"],
        "是不是": ["现货", "国补价", "免息"],
        "到手价": ["多少", "很划算"],
        "充电器": ["多少钱", "原装的吗"],
        "钢化膜": ["贴一下", "多少钱"],
        "手机壳": ["有吗", "多少钱"],
        "保修": ["多久", "期", "政策"],
        "售后": ["怎么样", "服务"],
        "配置": ["怎么样", "参数"],
        "续航": ["怎么样", "很强"],
        "拍照": ["效果怎么样", "很清晰"],
        "屏幕": ["多大", "很护眼"],
        "内存": ["多大", "够用"],
        "生日": ["快乐"], "恭喜": ["发财"],
        "注意": ["安全", "休息"],
        "辛苦": ["了"], "路上": ["注意安全"],
        "到家": ["跟我说一声"],
        "工作": ["顺利"], "身体": ["健康"],
        "一路": ["平安"], "万事": ["如意"],
        "新年": ["快乐"], "中秋": ["快乐"],
        "晚安": ["，早点休息"], "早上好": ["呀"],
        "在吗": ["？", "老板"], "老板": ["在吗", "多少钱"],
        "美女": ["你好"], "帅哥": ["你好"],
        "先生": ["您好"], "女士": ["您好"],
        "您好": ["，请问", "，这款有优惠"],
        "这款": ["多少钱", "有现货吗", "很划算"],
        "一台": ["多少钱"], "一个": ["手机壳", "充电器"],
        "帮我": ["看一下", "查一下库存", "算一下到手价"],
        "查一下": ["库存", "价格"],
        "算一下": ["到手价", "优惠后多少"],
        "发我": ["一下", "定位", "报价"],
        "加我": ["微信"], "加您": ["微信"],
        "我想买": ["手机", "荣耀手机", "个手机壳"],
        "买手机": ["多少钱", "有优惠吗", "推荐一下"],
        "这款手机": ["多少钱", "有现货吗", "续航怎么样"],
        "荣耀手机": ["多少钱", "有优惠吗", "推荐一下"],
        "今天晚上": ["一起吃饭", "早点休息", "见"],
        "明天早上": ["见", "一起出发", "叫我"],
        "下班了": ["回家", "一起吃饭", "吗"],
        "到家了": ["跟我说一声", "休息一下"],
        "吃饭了": ["吗", "没有", "一起"],
        "睡了吗": ["晚安", "早点休息"],
        "在干嘛": ["呢", "忙吗", "吃饭了吗"],
        "有空吗": ["一起吃饭", "帮个忙", "聊聊"],
        "方便吗": ["接电话", "聊一下", "发我一下"],
        "帮我": ["看一下", "查一下库存", "算一下到手价", "拿一下"],
        "给我": ["发一下", "看一下", "拿一下"],
        "发给我": ["一下", "看看", "定位"],
        "等我": ["一下", "一会儿", "马上到"],
        "等一下": ["马上好", "我查一下", "就来"],
        "马上就": ["到", "好", "来"],
        "快到了": ["等我一下", "楼下见"],
        "楼下": ["见", "等你", "超市"],
        "楼上": ["见", "等你", "办公室"],
        "店里": ["有现货", "见", "等你"],
        "店里见": ["等你", "马上到"],
        "国补后": ["多少钱", "到手价多少", "很划算"],
        "优惠后": ["多少钱", "到手价", "很划算"],
        "分期的话": ["免息吗", "一个月多少钱", "首付多少"],
        "以旧换新的话": ["能抵多少", "怎么操作"],
        "旧手机": ["能抵多少", "回收多少钱", "还能用"],
        "新款": ["到了吗", "多少钱", "有现货吗"],
        "新机": ["到了", "激活了", "好用吗"],
        "真机": ["看一下", "体验一下", "摸一下"],
        "样机": ["体验一下", "看一下", "有优惠吗"],
        "库存还有": ["吗", "多少", "不多"],
        "还有货": ["吗", "今天能拿", "不多"],
        "没货了": ["要等几天", "补货中", "预订一下"],
        "补货": ["中", "到了通知我", "要几天"],
        "预订": ["一下", "了", "多久到"],
        "预约": ["一下", "明天", "到店"],
        "到店": ["看一下", "体验", "自提"],
        "自提": ["可以吗", "今天", "店里"],
        "送货": ["上门", "到家", "今天"],
        "安装": ["一下", "好了", "师傅"],
        "调试": ["一下", "好了", "师傅"],
        "贴膜": ["多少钱", "贴一下", "钢化膜"],
        "手机壳": ["有吗", "多少钱", "推荐一下"],
        "充电器": ["多少钱", "原装的吗", "快充的吗"],
        "数据线": ["多少钱", "原装的吗", "快充的吗"],
        "耳机": ["多少钱", "降噪的吗", "推荐一下"],
        "手表": ["多少钱", "有现货吗", "推荐一下"],
        "平板": ["多少钱", "有现货吗", "推荐一下"],
        "电脑": ["多少钱", "有现货吗", "推荐一下"],
        "配置参数": ["发我一下", "看一下", "怎么样"],
        "参数": ["发我一下", "看一下", "怎么样"],
        "颜色": ["有哪几种", "推荐一下", "好看"],
        "内存": ["多大", "够用", "版本"],
        "存储": ["多大", "够用", "版本"],
        "电池": ["多大", "续航怎么样", "能换吗"],
        "续航": ["怎么样", "很强", "够用"],
        "拍照": ["效果怎么样", "很清晰", "好看"],
        "屏幕": ["多大", "很护眼", "清晰"],
        "快充": ["多少瓦", "很快", "有吗"],
        "无线充": ["有吗", "很快", "方便"],
        "防水": ["吗", "等级", "防尘"],
        "保修": ["多久", "期", "政策"],
        "售后": ["怎么样", "服务", "网点"],
        "维修": ["多少钱", "多久", "网点"],
        "换屏": ["多少钱", "多久", "原装的吗"],
        "换电池": ["多少钱", "多久", "原装的吗"],
        "碎屏险": ["多少钱", "有必要吗", "保多久"],
        "延保": ["多少钱", "有必要吗", "保多久"],
        "发票": ["开一下", "发我一下", "电子的"],
        "收据": ["开一下", "发我一下"],
        "合同": ["签一下", "看一下", "发我一下"],
        "身份证": ["带了吗", "需要", "拍照"],
        "云闪付": ["有吗", "下载一下", "绑卡"],
        "花呗": ["分期", "免息吗", "额度"],
        "免息": ["分期", "吗", "几期"],
        "首付": ["多少", "很低", "免首付吗"],
        "月供": ["多少", "一个月", "压力大吗"],
        "回收": ["多少钱", "估价", "旧手机"],
        "估价": ["一下", "多少", "旧手机"],
        "原装": ["的吗", "正品", "配件"],
        "正品": ["保证", "原装", "放心"],
        "全新": ["未拆封", "正品", "现货"],
        "二手": ["的吗", "几成新", "便宜"],
        "九五新": ["的吗", "便宜", "划算"],
        "成色": ["怎么样", "很好", "几成新"],
        "划算": ["吗", "很划算", "值得买"],
        "值得": ["买吗", "入手", "推荐"],
        "推荐": ["一下", "哪款", "性价比高的"],
        "性价比": ["高", "怎么样", "推荐"],
        "旗舰": ["机", "款", "配置"],
        "新款到了": ["通知我", "看一下", "多少钱"],
        "活动": ["什么时候结束", "力度大吗", "价"],
        "促销": ["活动", "价", "什么时候结束"],
        "赠品": ["有什么", "送什么", "礼包"],
        "礼包": ["有什么", "送什么", "大礼包"],
        "抽奖": ["中了吗", "活动", "砸金蛋"],
        "砸金蛋": ["中了吗", "活动", "试试"],
        "团购": ["价", "活动", "便宜"],
        "秒杀": ["价", "活动", "抢到了吗"],
        "拼单": ["吗", "一起", "便宜"],
        "直播": ["间", "带货", "优惠"],
        "直播间": ["优惠", "下单", "多少钱"],
        "下单": ["了", "吧", "链接"],
        "链接": ["发我一下", "下单", "看看"],
        "二维码": ["发我一下", "扫一下", "收款"],
        "扫码": ["支付", "付款", "加微信"],
        "付款码": ["出示一下", "扫一下"],
        "收款码": ["发我一下", "扫一下"],
        "转账": ["给你", "收到了吗", "记录"],
        "红包": ["发了", "收到了", "谢谢"],
        "退款": ["到账了吗", "多久", "申请"],
        "退货": ["申请", "多久", "运费"],
        "换货": ["申请", "多久", "有现货吗"],
        "快递": ["到了吗", "单号", "发了吗"],
        "包裹": ["到了吗", "签收了", "放哪了"],
        "外卖": ["到了吗", "点了吗", "吃什么"],
        "吃什么": ["好", "呢", "随便"],
        "随便": ["吃点", "吧", "你定"],
        "你定": ["吧", "吃什么", "去哪"],
        "去哪": ["吃", "玩", "逛"],
        "去哪玩": ["呢", "周末", "一起"],
        "周末": ["去哪玩", "休息", "加班吗"],
        "放假": ["了", "去哪玩", "休息"],
        "假期": ["去哪玩", "休息", "安排"],
        "旅游": ["去哪", "攻略", "一起"],
        "出差": ["去哪", "几天", "注意安全"],
        "开会": ["了", "几点", "在哪"],
        "培训": ["了", "几天", "在哪"],
        "考试": ["了", "加油", "难吗"],
        "面试": ["了", "加油", "怎么样"],
        "入职": ["了", "恭喜", "哪家公司"],
        "离职": ["了", "去哪", "手续"],
        "辞职": ["了", "去哪", "手续"],
        "跳槽": ["了", "去哪", "涨薪了吗"],
        "升职": ["了", "恭喜", "加薪了吗"],
        "加薪": ["了", "恭喜", "多少"],
        "发工资": ["了", "吗", "多少"],
        "工资": ["发了吗", "多少", "到账了吗"],
        "奖金": ["发了吗", "多少", "到账了吗"],
        "提成": ["多少", "发了吗", "到账了吗"],
        "业绩": ["怎么样", "达标了吗", "多少"],
        "目标": ["达成了吗", "多少", "加油"],
        "达标": ["了吗", "恭喜", "加油"],
        "加油": ["呀", "努力", "坚持"],
        "努力": ["工作", "学习", "赚钱"],
        "坚持": ["下去", "就是胜利", "住"],
        "成功": ["了", "恭喜", "上岸"],
        "上岸": ["了", "恭喜", "成功"],
        "恭喜": ["发财", "你", "上岸"],
        "发财": ["了", "恭喜", "暴富"],
        "暴富": ["了", "恭喜", "发财"],
        "好运": ["连连", "常伴", "来"],
        "平安": ["顺利", "喜乐", "健康"],
        "健康": ["长寿", "快乐", "平安"],
        "快乐": ["每一天", "幸福", "安康"],
        "幸福": ["美满", "快乐", "安康"],
        "美满": ["幸福", "家庭", "生活"],
        "顺利": ["平安", "完成", "通过"],
        "通过": ["了", "考试", "审核"],
        "审核": ["通过了吗", "多久", "结果"],
        "结果": ["出来了吗", "怎么样", "通知"],
        "通知": ["我一下", "到了", "发了"],
        "消息": ["收到了吗", "回一下", "发了"],
        "回一下": ["消息", "电话", "我"],
        "回电话": ["给我", "一下", "方便吗"],
        "接电话": ["方便吗", "一下", "了"],
        "打电话": ["给我", "方便吗", "聊一下"],
        "聊一下": ["方便吗", "微信", "电话"],
        "聊聊": ["吧", "微信", "近况"],
        "近况": ["怎么样", "如何", "好吗"],
        "最近": ["怎么样", "忙吗", "好吗"],
        "忙吗": ["最近", "有空吗", "吃饭了吗"],
        "累吗": ["休息一下", "辛苦了", "早点休息"],
        "辛苦": ["了", "你了", "啦"],
        "休息": ["一下", "吧", "好了吗"],
        "早点": ["休息", "睡", "回家"],
        "晚点": ["见", "聊", "回"],
        "改天": ["再聊", "再约", "见"],
        "改日": ["再聊", "再约", "见"],
        "下次": ["再聊", "再约", "见"],
        "下回": ["再聊", "再约", "见"],
        "回头": ["再聊", "再约", "见"],
        "回头见": ["拜拜", "再见"],
        "拜拜": ["晚安", "再见", "回头见"],
        "晚安": ["好梦", "早点休息", "拜拜"],
        "好梦": ["晚安", "成真", "连连"],
        "早安": ["呀", "新的一天", "加油"],
        "午安": ["呀", "休息一下", "好梦"],
        "晚安啦": ["好梦", "拜拜"],
        "早上好": ["呀", "新的一天", "加油"],
        "中午好": ["呀", "吃饭了吗", "休息一下"],
        "下午好": ["呀", "忙吗", "喝茶"],
        "晚上好": ["呀", "吃饭了吗", "休息"],
    ]

    /// 高频常用词（排序加成，生僻词自然沉底）。
    static let commonWords: Set<String> = [
        "屏幕", "再见", "决定", "工作", "现在", "时间",
        "朋友", "他们", "没关系", "门店", "样机", "内存",
        "稍等", "多少", "充电器", "吃饭", "晚安", "续航",
        "免费", "在吗", "一起", "不是", "回收", "首付",
        "为什么", "预约", "什么", "事情", "荣耀", "售后",
        "原装", "不客气", "店长", "优惠", "以旧换新", "云闪付",
        "建议", "正品", "重要", "花呗", "免息", "麻烦",
        "可能", "快充", "睡觉", "合同", "今天", "方便",
        "谢谢", "退款", "到货", "马上", "原因", "你们",
        "电池", "估价", "我们", "恭喜", "库存", "自己",
        "快乐", "问题", "可以", "自提", "划算", "结果",
        "安装", "早上好", "发票", "不好意思", "我想", "比较",
        "钢化膜", "付款", "好的", "东西", "方法", "对的",
        "便宜", "平板", "全新", "生日", "到手价", "电话",
        "应该", "分期", "介绍", "没问题", "安全", "客户",
        "贴膜", "注意", "昨天", "地方", "特别", "你好",
        "老板", "简单", "知道", "拍照", "微信", "哪里",
        "手机", "国补", "选择", "手机壳", "怎么", "觉得",
        "真的", "推荐", "经常", "对不起", "多少钱", "全部",
        "喜欢", "已经", "活动", "价格", "缺货", "想要",
        "中国", "地址", "需要", "没有", "保修", "打算",
        "健康", "身份证", "明天", "配置", "电脑", "二手",
        "请问", "时候", "非常", "使用", "回家", "耳机",
        "手表", "订单", "现货", "正在", "是的", "老师",
        "产品", "快速", "支付宝", "公司", "销售", "维修",
        "快递", "学生", "但是", "因为", "还有", "所以",
        "如果", "折扣", "收到", "辛苦",
    ]

    // MARK: 候选收尾（去重 + 排序 + 截断）

    private func finalize(_ pool: [ImeCandidate])
        -> [ImeCandidate] {
        // 按文字去重：整句/分段/联想/纠正走不同
        // 路径得到同一个词，只留最高分一条
        // （同分留消耗更长的），候选里绝不重复。
        var best: [String: ImeCandidate] = [:]
        for cand in pool {
            if let existing = best[cand.text] {
                if cand.score > existing.score
                    || (cand.score == existing.score
                        && cand.consumed > existing.consumed) {
                    best[cand.text] = cand
                }
            } else {
                best[cand.text] = cand
            }
        }
        // 删除过的词隐藏（兜底原文与自定义短语除外，
        // 永远留上屏出口）。
        let visible = best.values.filter {
            $0.kind == .raw || $0.kind == .custom
                || !isDemoted(code: $0.code, text: $0.text)
        }
        let sorted = visible.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.consumed != $1.consumed {
                return $0.consumed > $1.consumed
            }
            return $0.text < $1.text
        }
        var out = Array(sorted.prefix(12))
        // 兜底原文永远留一个位置（删词后仍能上屏）。
        if let raw = sorted.first(where: { $0.kind == .raw }),
           !out.contains(where: { $0.kind == .raw }) {
            if out.count >= 24 { out[23] = raw }
            else { out.append(raw) }
        }
        return out
    }
}

extension ImeEngine {
    /// 补的音节（原表缺的口语/儿化音）。
    static let extraSyllables: [String: String] = [
        "o": "哦噢", "lo": "咯", "zhei": "这", "dia": "嗲",
        "kei": "刻",
        "fiao": "瞟", "tei": "忒", "rua": "挼", "shuan": "栓",
    ]

    /// 单字母简拼最常用字。
    static let initialChars: [Character: Character] = [
        "b": "不", "c": "吃", "d": "的", "f": "发",
        "g": "个", "h": "好", "j": "就", "k": "看",
        "l": "了", "m": "吗", "n": "你", "p": "怕",
        "q": "去", "r": "人", "s": "是", "t": "他",
        "w": "我", "x": "想", "y": "有", "z": "在",
    ]

    /// 未打完单字母尾巴的口语续接字。
    static let tailChars: [Character: Character] = [
        "b": "吧", "d": "的", "l": "了", "m": "吗",
        "n": "呢", "y": "呀", "h": "好", "w": "我",
        "g": "个", "s": "是", "z": "在", "r": "人",
        "t": "他", "j": "就", "q": "去", "x": "想",
        "c": "吃", "f": "发", "k": "看", "p": "怕",
    ]

    /// 尾部联想：整句/词后最常见的续接。
    static let associations: [String: [String]] = [
        "你好": ["吗", "呀"], "谢谢": ["你", "您"],
        "在吗": ["？"], "好的": ["，收到"],
        "我": ["们", "想", "是"], "你": ["好", "们", "是"],
        "荣耀": ["手机", "平板"], "手机": ["壳", "膜"],
        "多少": ["钱"], "什么": ["时候", "意思"],
        "怎么": ["样", "办"], "可以": ["吗", "的"],
        "没问题": ["，包在我身上"], "稍等": ["一下"],
        "马上": ["到", "来"], "今天": ["晚上", "下午"],
        "明天": ["见", "早上"], "生日": ["快乐"],
        "恭喜": ["发财"], "注意": ["安全"],
        "辛苦": ["了"], "麻烦": ["你", "了"],
        "不好意思": ["，打扰了"], "对不起": ["，我错了"],
        "优惠": ["价", "券"], "价格": ["多少"],
        "库存": ["还有吗"], "现货": ["吗"],
        "国补": ["后多少"], "分期": ["免息"],
        "微信": ["号", "支付"], "电话": ["号码"],
        "地址": ["在哪里"], "时间": ["到了"],
        "工作": ["顺利"], "身体": ["健康"],
        "一路": ["平安"], "万事": ["如意"],
    ]

    /// 常用字序（手工整理的高频字表，仅用于排序）。
    static let commonChars =
        "的一是了不在有个人这上中大为来我到出要以时和地们得可下对生也子就道他会多发于自之用年过家学对可她里后小么心多天而能好都然没日于起还发成事只作当想看文无开手十用主行方又如前所本见经头面公同三已老从动两长知民样现分将外但身些与高意进把法此好回二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉林律叫且究观越织装影算低持音众书布复容儿须际商非验连断深难近矿千周委素技备半办青省列习响约支般史感劳便团往酸历市克何除消构府称太准精值号率族维划选标写存候毛亲快效斯院查江型眼王按格养易置派层片始却专状育厂京识适属圆包火住调满县局照参红细引听该铁价严龙飞"

    // MARK: 五笔 / 双拼

    /// 五笔候选：常用字词编码前缀匹配，精确优先。
    func wubiCandidates(for rawInput: String,
                        context: String = "") -> ImeResult {
        return memo("wubiCandidates|" + rawInput + "|" + context) {
            wubiCandidatesImpl(for: rawInput, context: context)
        }
    }

    private func wubiCandidatesImpl(for rawInput: String,
                        context: String = "") -> ImeResult {
        let input = rawInput.lowercased()
            .filter { $0.isLetter }
        guard !input.isEmpty else { return ImeResult() }
        var out: [ImeCandidate] = []
        var seen = Set<String>()
        let matches = Self.wubiTable
            .filter { $0.0.hasPrefix(input) }
            .sorted {
                ($0.0 == input ? 0 : 1, $0.0.count, $0.1)
                    < ($1.0 == input ? 0 : 1, $1.0.count, $1.1)
            }
        for (code, text) in matches.prefix(30)
        where seen.insert(text).inserted {
            out.append(ImeCandidate(
                text: text,
                consumed: min(input.count, code.count),
                code: code, kind: .word,
                score: (code == input ? 500 : 300)
                    + weightBonus(code: code, text: text,
                        contextNext: context.isEmpty
                            ? [] : Set(nextWordAssociations(
                                context: context)))))
        }
        if out.isEmpty {
            out.append(ImeCandidate(
                text: input, consumed: input.count,
                code: input, kind: .raw, score: 0))
        }
        out.sort { $0.score > $1.score }
        return ImeResult(candidates: out, segmented: input)
    }

    /// 小鹤双拼：两键一音节转全拼后走拼音引擎，
    /// consumed 按比例折回双拼键数。
    func shuangpinCandidates(for rawInput: String,
                             context: String = "")
        -> ImeResult {
        return memo("shuangpinCandidates|" + rawInput + "|" + context) {
            shuangpinCandidatesImpl(for: rawInput, context: context)
        }
    }

    private func shuangpinCandidatesImpl(for rawInput: String,
                             context: String = "")
        -> ImeResult {
        let input = rawInput.lowercased()
            .filter { $0.isLetter }
        guard !input.isEmpty else { return ImeResult() }
        let pinyin = Self.shuangpinToPinyin(input)
        guard !pinyin.isEmpty else {
            return ImeResult(candidates: [ImeCandidate(
                text: input, consumed: input.count,
                code: input, kind: .raw, score: 0)],
                segmented: input)
        }
        var result = pinyinCandidates(for: pinyin,
                                      context: context)
        result.candidates = result.candidates.map { cand in
            var c = cand
            c.consumed = cand.consumed >= pinyin.count
                ? input.count
                : max(1, min(input.count,
                             cand.consumed * input.count
                                 / max(pinyin.count, 1)))
            return c
        }
        result.segmented = input
        return result
    }

    private static func shuangpinToPinyin(_ input: String)
        -> String {
        // 小鹤双拼韵母表（声母键即本身，zh/ch/sh=v/i/u）。
        let finals: [Character: String] = [
            "q": "iu", "w": "ei", "e": "e", "r": "uan",
            "t": "ue", "y": "un", "u": "u", "i": "i",
            "o": "uo", "p": "ie", "a": "a", "s": "ong",
            "d": "ai", "f": "en", "g": "eng", "h": "ang",
            "j": "an", "k": "ao", "l": "ing", "z": "ou",
            "x": "ia", "c": "in", "v": "ui", "b": "in",
            "n": "iao", "m": "ian",
        ]
        let initials: [Character: String] = [
            "v": "zh", "i": "ch", "u": "sh",
        ]
        let chars = Array(input)
        var out = ""
        var i = 0
        while i < chars.count {
            if i + 1 < chars.count {
                let initial = initials[chars[i]]
                    ?? String(chars[i])
                if let final = finals[chars[i + 1]] {
                    out += initial + final
                    i += 2
                    continue
                }
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }

    /// 五笔常用字词（86 版一级/二级简码为主）。
    static let wubiTable: [(String, String)] = [
        ("r", "的"), ("g", "一"), ("j", "是"), ("i", "不"),
        ("b", "了"), ("w", "人"), ("q", "我"), ("d", "在"),
        ("e", "有"), ("wb", "他"), ("p", "这"), ("wh", "个"),
        ("h", "上"), ("wu", "们"), ("go", "来"), ("gc", "到"),
        ("jf", "时"), ("dd", "大"), ("f", "地"), ("o", "为"),
        ("bb", "子"), ("k", "中"), ("wq", "你"), ("yu", "说"),
        ("tg", "生"), ("l", "国"), ("rh", "年"), ("ud", "着"),
        ("yi", "就"), ("vp", "那"), ("t", "和"), ("s", "要"),
        ("v", "她"), ("bm", "出"), ("bn", "也"), ("tj", "得"),
        ("jfd", "里"), ("rg", "后"), ("th", "自"), ("c", "以"),
        ("wfc", "会"), ("pe", "家"), ("sk", "可"), ("gh", "下"),
        ("dm", "而"), ("fp", "过"), ("gd", "天"), ("fc", "去"),
        ("ce", "能"), ("cf", "对"), ("ih", "小"), ("qq", "多"),
        ("qd", "然"), ("gf", "于"), ("n", "心"), ("ip", "学"),
        ("tc", "么"), ("pp", "之"), ("ft", "都"), ("vb", "好"),
        ("rhf", "看"), ("fh", "起"), ("vck", "发"), ("iv", "当"),
        ("im", "没"), ("dn", "成"), ("kw", "只"), ("vk", "如"),
        ("gk", "事"), ("rc", "把"), ("gip", "还"), ("et", "用"),
        ("tx", "第"), ("su", "样"), ("ut", "道"), ("shn", "想"),
        ("wt", "作"), ("tkh", "种"), ("ga", "开"), ("ug", "美"),
        ("ukn", "总"), ("ww", "从"), ("fq", "无"), ("nge", "情"),
        ("nng", "己"), ("dmjd", "面"), ("jb", "最"), ("vv", "女"),
        ("wj", "但"), ("gm", "现"), ("ue", "前"), ("hxf", "些"),
        ("rn", "所"), ("m", "同"), ("jj", "日"), ("rt", "手"),
        ("ccc", "又"), ("tf", "行"), ("ujn", "意"), ("fcl", "动"),
        ("yy", "方"), ("ad", "期"), ("px", "它"), ("udi", "头"),
        ("x", "经"), ("ta", "长"), ("qt", "儿"), ("lk", "回"),
        ("wug", "位"), ("wv", "分"), ("ep", "爱"), ("ftx", "老"),
        ("ld", "因"), ("tve", "很"), ("xw", "给"), ("qk", "名"),
        ("if", "法"), ("uj", "间"), ("dw", "斯"), ("td", "知"),
        ("an", "世"), ("wtf", "什"), ("gmw", "两"), ("uq", "次"),
        ("wgk", "使"), ("tm", "身"), ("ftj", "者"), ("pu", "被"),
        ("ym", "高"), ("nnn", "已"), ("us", "亲"), ("adw", "其"),
        ("fj", "进"), ("hx", "此"), ("ytd", "话"), ("ipk", "常"),
        ("gn", "与"), ("itd", "活"), ("ghd", "正"), ("dgk", "感"),
        ("mq", "见"), ("je", "明"), ("ukd", "问"), ("lt", "力"),
        ("gj", "理"), ("hk", "点"), ("pg", "定"), ("fgh", "十"),
        ("kl", "中国"), ("wqu", "我们"), ("wqvb", "你好"),
        ("ytm", "谢"), ("eedc", "朋友"), ("jney", "电脑"),
        ("jfuj", "时间"), ("wygd", "今天"), ("jegd", "明天"),
        ("jtgd", "昨天"), ("aawt", "工作"), ("ipnu", "学习"),
        ("ipsu", "学校"), ("ftjg", "老师"), ("iptg", "学生"),
        ("rtsm", "手机"), ("aps", "荣"), ("yqo", "耀"),
        ("lgy", "国补"), ("qev", "多少钱"), ("xkw", "强"),
        ("uk", "部"), ("bh", "耻"), ("sm", "机"), ("jn", "电"),
        ("ey", "脑"), ("su", "样"), ("tr", "我"), ("ww", "从"),
    ]


}
