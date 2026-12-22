import Foundation

/// 本地智能（7.0）：规则 + 词频 + bigram，全部
/// 本机计算、无网络。不是大模型：纠错靠拼音近音/
/// 邻键/编辑距离，联想靠常用搭配表，语音修正靠
/// 同音词表 + 标点/金额规则。离线语音推理引擎
/// 仍未接入，识别走系统语音，这里只做文本后处理。

/// 键盘诊断计数（App Group，主 App 键盘页可复制）。
enum KBDiag {
    static let keys = [
        "keyboardUsed", "fullAccessSeen",
        "correctionShown", "correctionPicked",
        "voicePartial", "voiceCorrected",
        "panelPage", "associationTap",
    ]
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: "group.com.yang.workbench")
            ?? .standard
    }
    static func bump(_ key: String) {
        let k = "yang-kb-diag-" + key
        defaults.set(defaults.integer(forKey: k) + 1,
                     forKey: k)
    }
    static func count(_ key: String) -> Int {
        defaults.integer(forKey: "yang-kb-diag-" + key)
    }
    static func summary() -> String {
        let labels = [
            "correctionShown": "纠错候选出现",
            "correctionPicked": "纠错候选选用",
            "voicePartial": "语音实时识别",
            "voiceCorrected": "语音自动修正",
            "panelPage": "工具面板翻页",
            "associationTap": "联想词选用",
        ]
        return keys.map {
            "\(labels[$0] ?? $0)：\(count($0))"
        }.joined(separator: "\n")
    }
}

/// 语音文本后处理：去口头禅、同音词按常用搭配
/// 修正、重复词去重、金额格式化、自动标点。
enum VoiceCorrector {

    /// 同音/近音误识 → 常用词（长词优先匹配）。
    static let fixes: [(String, String)] = [
        ("以旧换新", "以旧换新"), ("以就换新", "以旧换新"),
        ("一旧换新", "以旧换新"), ("以旧换心", "以旧换新"),
        ("钢化模", "钢化膜"), ("刚化膜", "钢化膜"),
        ("刚化模", "钢化膜"), ("手机客", "手机壳"),
        ("手鸡壳", "手机壳"), ("手鸡", "手机"),
        ("容耀", "荣耀"), ("荣药", "荣耀"), ("龙耀", "荣耀"),
        ("过补", "国补"), ("国不", "国补"), ("郭补", "国补"),
        ("威信", "微信"), ("为信", "微信"),
        ("忧惠", "优惠"), ("优会", "优惠"),
        ("库纯", "库存"), ("裤存", "库存"),
        ("现或", "现货"), ("线货", "现货"),
        ("分奇", "分期"), ("芬期", "分期"),
        ("冲电器", "充电器"), ("充电气", "充电器"),
        ("快冲", "快充"), ("续行", "续航"),
        ("骚等", "稍等"), ("手到", "收到"), ("收道", "收到"),
        ("再吗", "在吗"), ("在吗吗", "在吗"),
        ("多烧钱", "多少钱"), ("多少钱钱", "多少钱"),
        ("只道", "知道"), ("知到", "知道"),
        ("喜换", "喜欢"), ("觉的", "觉得"),
        ("需药", "需要"), ("想买个", "想买个"),
        ("买个手", "买个手"), ("卖个手机", "买个手机"),
        ("到手价价", "到手价"), ("到受价", "到手价"),
        ("地止", "地址"), ("电活", "电话"),
        ("时见", "时间"), ("明添", "明天"),
        ("今添", "今天"), ("怎摸", "怎么"),
        ("什摸", "什么"), ("可一", "可以"),
        ("没问提", "没问题"), ("麻饭", "麻烦"),
        ("谢些", "谢谢"), ("不客汽", "不客气"),
        ("云闪付付", "云闪付"), ("花背", "花呗"),
        ("免吸", "免息"), ("首负", "首付"),
        ("保修期期", "保修期"), ("碎屏线", "碎屏险"),
        ("贴模", "贴膜"), ("蓝压", "蓝牙"),
        ("耳鸡", "耳机"), ("平版", "平板"),
        ("电恼", "电脑"), ("屏目", "屏幕"),
        ("电池池", "电池"), ("内纯", "内存"),
        ("荣要", "荣耀"), ("容要", "荣耀"),
        ("库寸", "库存"), ("线或", "现货"),
        ("过不", "国补"), ("国布", "国补"),
        ("云山付", "云闪付"), ("云善付", "云闪付"),
        ("面息", "免息"), ("芬奇", "分期"),
        ("有惠", "优惠"), ("价各", "价格"),
        ("到手加", "到手价"), ("到首价", "到手价"),
        ("充电机", "充电器"), ("微新", "微信"),
        ("多少前", "多少钱"), ("手机好", "手机号"),
        ("电话号吗", "电话号码"), ("第址", "地址"),
        ("稍登", "稍等"), ("马商", "马上"),
        ("卸卸", "谢谢"), ("作天", "昨天"),
        ("现再", "现在"), ("店涨", "店长"),
        ("客护", "客户"), ("门电", "门店"),
        ("手标", "手表"), ("序航", "续航"),
        ("参书", "参数"), ("包修", "保修"),
        ("受后", "售后"), ("发飘", "发票"),
        ("合通", "合同"), ("身份正", "身份证"),
        ("银航卡", "银行卡"), ("支负宝", "支付宝"),
        ("洪包", "红包"), ("转帐", "转账"),
        ("退宽", "退款"), ("预月", "预约"),
        ("到或", "到货"), ("缺或", "缺货"),
        ("活东", "活动"), ("赠平", "赠品"),
        ("礼平", "礼品"), ("颜射", "颜色"),
        ("黑射", "黑色"), ("白射", "白色"),
        ("性价比比", "性价比"), ("原装装", "原装"),
    ]

    /// 可点选替换的同音备选（修正处点选换字）。
    static let homophones: [(String, [String])] = [
        ("手机", ["手记"]), ("荣耀", ["容耀"]),
        ("国补", ["过补"]), ("微信", ["威信"]),
        ("优惠", ["优会"]), ("库存", ["库纯"]),
        ("现货", ["线货"]), ("分期", ["分奇"]),
        ("买", ["卖", "迈"]), ("卖", ["买"]),
        ("在", ["再"]), ("再", ["在"]),
        ("的", ["得", "地"]), ("得", ["的"]),
        ("是", ["事", "式"]), ("钱", ["前"]),
        ("贵", ["柜"]), ("新", ["心", "信"]),
        ("旧", ["就"]), ("换", ["还"]),
        ("充", ["冲"]), ("电", ["店"]),
        ("膜", ["模", "摸"]), ("壳", ["客"]),
        ("时", ["事"]), ("间", ["见"]),
        ("明", ["名"]), ("收", ["手"]),
        ("到", ["道"]), ("稍", ["骚"]),
        ("等", ["登"]), ("吗", ["马", "妈"]),
        ("呢", ["哪"]), ("吧", ["把"]),
        ("好", ["号"]), ("你", ["拟"]),
        ("我", ["握"]), ("了", ["乐"]),
        ("货", ["或"]), ("价", ["假"]),
        ("格", ["个"]), ("信", ["新"]),
        ("期", ["奇"]), ("惠", ["会"]),
    ]

    static func alternatives(
        in text: String
    ) -> [(word: String, options: [String])] {
        var out: [(String, [String])] = []
        var seen = Set<String>()
        for (word, options) in homophones
        where text.contains(word) && seen.insert(word).inserted {
            out.append((word, options))
            if out.count >= 6 { break }
        }
        return out
    }

    /// 主修正入口。addPunctuation=false 时不补句末标点。
    static func correct(_ raw: String,
                        addPunctuation: Bool = true) -> String {
        var s = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return s }

        // 去口头禅：只删独立出现的，不动词内字
        // （旧版删「额」会把金额变成金）。
        for filler in ["嗯嗯嗯", "嗯嗯", "呃呃", "啊啊啊"] {
            s = s.replacingOccurrences(of: filler, with: "")
        }
        for filler in ["嗯", "呃", "额"] {
            s = s.replacingOccurrences(
                of: "，" + filler + "，", with: "，")
            s = s.replacingOccurrences(
                of: "。" + filler + "，", with: "。")
            if s.hasPrefix(filler + "，")
                || s.hasPrefix(filler + "、") {
                s = String(s.dropFirst(2))
            } else if s.hasPrefix(filler),
                      s.count > 1,
                      !"，。？！".contains(s[s.index(
                          after: s.startIndex)]) {
                // 句首单字口头禅（嗯我想…），但
                // 额度/额外这类词不删。
                let second = s[s.index(after: s.startIndex)]
                if !"度外定名".contains(second) {
                    s = String(s.dropFirst())
                }
            }
        }
        for filler in ["就是说", "然后然后", "那个那个"] {
            s = s.replacingOccurrences(of: filler, with: "")
        }
        // 口述标点词转标点。
        for (word, mark) in [("感叹号", "！"), ("逗号", "，"),
                             ("句号", "。"), ("问号", "？"),
                             ("冒号", "："), ("顿号", "、")] {
            s = s.replacingOccurrences(of: word, with: mark)
        }
        // 半角标点转全角、重复标点合并。
        for (half, full) in [(",", "，"), ("?", "？"),
                             ("!", "！"), (";", "；")] {
            s = s.replacingOccurrences(of: half, with: full)
        }
        while s.contains("。。") {
            s = s.replacingOccurrences(of: "。。", with: "。")
        }
        s = s.replacingOccurrences(of: "，。", with: "。")
        s = s.replacingOccurrences(of: "，，", with: "，")
        // 句首口头禅「那个」去掉，句中保留指代。
        while s.hasPrefix("那个") {
            s = String(s.dropFirst(2))
        }
        if s.hasSuffix("啊") || s.hasSuffix("呀啊") {
            s = String(s.dropLast())
        }
        // CJK 间空格去掉。
        s = s.replacingOccurrences(of: " ", with: "")

        // 同音词修正（长词优先）。
        for (wrong, right) in fixes.sorted(
            by: { $0.0.count > $1.0.count })
        where wrong != right {
            s = s.replacingOccurrences(of: wrong, with: right)
        }

        // 重复词去重：单字重复（我我/的的）与
        // 常用双字词连说两遍（手机手机→手机，
        // 但保留 谢谢/看看 这类叠词）。
        s = dedupe(s)

        // 金额格式化：三千五块→3500元 等。
        s = formatMoney(s)

        // 句末标点。
        if addPunctuation, let last = s.last,
           !"。？！…，、；：,.?!".contains(last) {
            let question = ["吗", "呢", "么", "多少",
                            "怎么", "什么", "哪里", "哪",
                            "谁", "为什么", "几", "有没有",
                            "是不是", "好不好"]
                .contains { s.contains($0) }
            s += question ? "？" : "。"
        }
        return s
    }

    private static func dedupe(_ input: String) -> String {
        var s = input
        let keepDoubles: Set<String> = [
            "谢谢", "看看", "听听", "想想", "试试",
            "等等", "慢慢", "好好", "天天", "人人",
            "妈妈", "爸爸", "哥哥", "姐姐", "弟弟",
            "妹妹", "宝宝", "爷爷", "奶奶",
        ]
        for word in ["手机", "荣耀", "微信", "优惠",
                     "库存", "现货", "分期", "国补",
                     "价格", "时间", "明天", "今天",
                     "可以", "没有", "知道", "喜欢",
                     "需要", "麻烦", "稍等", "马上"] {
            s = s.replacingOccurrences(
                of: word + word, with: word)
        }
        // 整段连说两遍去重（我们我们→我们、
        // 手机壳手机壳→手机壳），叠词表内保留。
        for len in stride(from: 4, through: 2, by: -1) {
            var chars = Array(s)
            var i = 0
            while i + len * 2 <= chars.count {
                let a = String(chars[i..<(i + len)])
                let b = String(chars[(i + len)..<(i + len * 2)])
                if a == b,
                   !a.contains(where: {
                       "，。？！".contains($0)
                           || $0.isNumber || ($0.isASCII && $0.isLetter)
                   }) {
                    chars.removeSubrange(
                        (i + len)..<(i + len * 2))
                } else {
                    i += 1
                }
            }
            s = String(chars)
        }
        // 单字连打去重（保留叠词表内）。
        var chars = Array(s)
        var i = 1
        while i < chars.count {
            if chars[i] == chars[i - 1],
               !"，。？！…".contains(chars[i]),
               !chars[i].isNumber, !(chars[i].isASCII && chars[i].isLetter) {
                let pair = String([chars[i - 1], chars[i]])
                if !keepDoubles.contains(pair) {
                    chars.remove(at: i)
                    continue
                }
            }
            i += 1
        }
        return String(chars)
    }

    // MARK: 金额

    private static let digits: [Character: Int] = [
        "零": 0, "一": 1, "二": 2, "两": 2, "三": 3,
        "四": 4, "五": 5, "六": 6, "七": 7, "八": 8,
        "九": 9,
    ]

    /// 解析中文金额短语：三千五=3500、一万二=12000、
    /// 五百=500、三千五百=3500、两千零五十=2050。
    static func parseChineseAmount(_ text: String) -> Int? {
        let chars = Array(text)
        guard !chars.isEmpty else { return nil }
        var total = 0
        var section = 0
        var pending: Int?
        var lastUnit = 1
        var sawAny = false
        for ch in chars {
            if let d = digits[ch] {
                pending = d
                sawAny = true
            } else if ch == "十" || ch == "百"
                        || ch == "千" {
                let unit = ch == "十" ? 10
                    : ch == "百" ? 100 : 1000
                section += (pending ?? 1) * unit
                pending = nil
                lastUnit = unit
                sawAny = true
            } else if ch == "万" {
                section += pending ?? 0
                total += (section == 0 ? 1 : section) * 10000
                section = 0
                pending = nil
                lastUnit = 10000
                sawAny = true
            } else {
                return nil
            }
        }
        if let p = pending {
            // 省略尾单位：三千五→五是百位，
            // 一万二→二是千位。
            if lastUnit >= 100 {
                section += p * (lastUnit / 10)
            } else {
                section += p
            }
        }
        let value = total + section
        return sawAny && value > 0 ? value : nil
    }

    private static func formatMoney(_ input: String) -> String {
        var s = input
        let amountChars = Set("零一二两三四五六七八九十百千万")
        // 找连续金额短语，后跟 块/元/钱 或整句即金额，
        // 或前有 价格/售价/到手/优惠 后。
        let chars = Array(s)
        var out = ""
        var i = 0
        while i < chars.count {
            if amountChars.contains(chars[i]) {
                var j = i
                while j < chars.count,
                      amountChars.contains(chars[j]) {
                    j += 1
                }
                let phrase = String(chars[i..<j])
                let next: Character? = j < chars.count
                    ? chars[j] : nil
                let wholeSentence = i == 0 && j == chars.count
                let moneyNext = next == "块" || next == "元"
                    || next == "钱"
                let moneyPrev = out.hasSuffix("价格")
                    || out.hasSuffix("售价")
                    || out.hasSuffix("到手")
                    || out.hasSuffix("优惠后")
                    || out.hasSuffix("是")
                        && phrase.count >= 3
                if phrase.count >= 2,
                   moneyNext || wholeSentence || moneyPrev,
                   let value = parseChineseAmount(phrase) {
                    out += String(value)
                    if moneyNext {
                        out += "元"
                        i = j + 1
                        // 三千五百块钱→3500元（不留钱）。
                        if next == "块", i < chars.count,
                           chars[i] == "钱" {
                            i += 1
                        }
                    } else {
                        i = j
                    }
                    continue
                }
                out += phrase
                i = j
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        s = out
        // 数字金额：3500块/3500块钱→3500元。
        var result = ""
        let rc = Array(s)
        var k = 0
        while k < rc.count {
            if rc[k].isNumber {
                var j = k
                while j < rc.count, rc[j].isNumber { j += 1 }
                if j < rc.count, rc[j] == "块" {
                    result += String(rc[k..<j]) + "元"
                    k = j + 1
                    if k < rc.count, rc[k] == "钱" { k += 1 }
                    continue
                }
                result += String(rc[k..<j])
                k = j
            } else {
                result.append(rc[k])
                k += 1
            }
        }
        return result
    }
}

/// 本地文本工具（7.4）：润色/精简为本地规则
/// （去口头禅、同音修正、标点、去重复），不是
/// 大模型；翻译只有小词典单词对照，在线翻译
/// 未接入，如实标注、不假装。联网开关开启也
/// 不上传文本（当前无在线 AI 服务接入）。
enum TextTools {
    /// 润色：语音修正规则 + 句首大写（英文）。
    static func polish(_ raw: String) -> String {
        var s = VoiceCorrector.correct(raw)
        if let first = s.first, first.isLetter,
           first.isASCII {
            s = first.uppercased() + s.dropFirst()
        }
        return s
    }

    /// 精简：去口头禅/冗余词、压缩重复标点，
    /// 不改原意、不补标点。
    static func condense(_ raw: String) -> String {
        var s = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        for filler in ["嗯", "呃", "额", "那个", "就是说",
                       "然后然后", "其实的话", "我觉得吧"] {
            s = s.replacingOccurrences(of: filler, with: "")
        }
        s = VoiceCorrector.correct(s, addPunctuation: false)
        while s.contains("。。") {
            s = s.replacingOccurrences(of: "。。", with: "。")
        }
        while s.contains("，，") {
            s = s.replacingOccurrences(of: "，，", with: "，")
        }
        return s
    }

    /// 翻译：仅本地小词典（整词/短语对照）。
    /// 命中返回对照，未命中返回 nil，界面如实
    /// 显示「未接入在线翻译」。
    static let miniDict: [String: String] = [
        "你好": "Hello", "谢谢": "Thank you",
        "多少钱": "How much is it?",
        "有现货吗": "Is it in stock?",
        "手机": "phone", "优惠": "discount",
        "价格": "price", "库存": "stock",
        "保修": "warranty", "分期": "installment",
        "地址": "address", "电话": "phone number",
        "微信": "WeChat", "再见": "Goodbye",
        "早上好": "Good morning", "晚安": "Good night",
        "hello": "你好", "thanks": "谢谢",
        "price": "价格", "phone": "手机",
        "discount": "优惠", "warranty": "保修",
    ]

    static func translate(_ raw: String) -> String? {
        let key = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
            .trimmingCharacters(
                in: CharacterSet(charactersIn: "。？！.?!"))
        if let hit = miniDict[key] { return hit }
        return miniDict[key.lowercased()]
    }
}
