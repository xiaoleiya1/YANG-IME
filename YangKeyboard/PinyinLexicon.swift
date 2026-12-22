import Foundation

/// YANG 输入法词库（7.6 两端共用同一张表）。
/// 来源：本仓原有手工词库（iOS+安卓并集）+ 手工
/// 扩充的日常/门店高频词 + 构词法生成的常用组合
/// （动词+了/一下/起来、名词+里/上、数词+量词等）。
/// 不含微信私有词库、不含 GPL 词库、不抓取任何
/// 第三方私有数据。词条按词频从高到低排列，
/// @后数字为词频分（越高越靠前），两端同表同序。
/// 切分与候选由 ImeEngine 负责。
enum PinyinLexicon {

    /// 音节 → 常用字（按常用度排序，生僻字沉底）。
    static let syllables: [String: String] = [
        "a": "啊阿呵", "ai": "爱艾碍矮哎挨", "an": "安按案暗岸",
        "ang": "昂盎", "ao": "奥澳傲熬凹袄", "ba": "把八吧爸拔霸巴叭",
        "bai": "白百摆拜败", "ban": "办半班般板版搬伴拌斑", "bang": "帮棒绑榜磅傍",
        "bao": "包宝报保抱薄饱爆煲暴雹鲍", "bei": "被北备倍背杯辈悲碑贝呗钡", "ben": "本奔笨",
        "beng": "崩蹦泵", "bi": "比必笔币闭避毕壁鼻碧臂", "bian": "边变便编遍扁辩辨",
        "biao": "表标彪", "bie": "别瘪", "bin": "宾滨彬",
        "bing": "并病冰兵饼丙槟", "bo": "播波博薄拨伯泊玻搏铂脖膊", "bu": "不部步补布捕",
        "ca": "擦", "cai": "才菜财材彩裁采猜蔡", "can": "参餐残惨蚕",
        "cang": "藏仓苍舱", "cao": "草操槽曹", "ce": "测侧策册厕",
        "cen": "岑", "ceng": "曾层蹭", "cha": "查茶差插察叉岔",
        "chai": "拆柴差", "chan": "产单缠铲颤阐", "chang": "长常场唱厂尝肠畅偿敞",
        "chao": "超朝潮吵炒抄", "che": "车彻撤扯", "chen": "陈沉晨衬趁尘臣",
        "cheng": "成程城承诚称乘橙", "chi": "吃持迟池尺赤翅齿", "chong": "重冲充宠虫崇",
        "chou": "抽愁丑臭筹仇", "chu": "出除处初触储厨础楚", "chuai": "揣踹",
        "chuan": "传穿船串喘川", "chuang": "创窗床闯疮", "chui": "吹垂锤",
        "chun": "春纯唇蠢醇", "chuo": "戳绰", "ci": "此次词辞磁刺慈瓷",
        "cong": "从丛聪葱匆", "cou": "凑", "cu": "粗促醋簇",
        "cuan": "窜蹿", "cui": "催脆翠粹", "cun": "存村寸",
        "cuo": "错措搓挫", "da": "大打达答搭", "dai": "带代待戴贷袋呆",
        "dan": "但单担蛋淡弹胆丹", "dang": "当党档挡荡", "dao": "到道导倒刀岛盗稻",
        "de": "的得德地", "dei": "得", "deng": "等登灯邓凳瞪",
        "di": "地第低底弟递滴敌迪抵", "dia": "嗲", "dian": "点店电典垫殿颠碘",
        "diao": "调掉吊钓雕刁", "die": "跌叠蝶爹碟", "ding": "定顶订钉盯丁鼎",
        "diu": "丢", "dong": "东动懂冬洞冻栋", "dou": "都斗豆逗抖陡痘",
        "du": "读度独毒堵赌渡肚杜督妒", "duan": "段断短端锻", "dui": "对队堆兑",
        "dun": "顿吨蹲盾钝炖", "duo": "多夺朵躲堕哆", "e": "饿额鹅恶俄哦遏锇",
        "ei": "诶", "en": "恩嗯", "er": "二而耳儿尔饵洱",
        "fa": "发法罚乏伐", "fan": "反饭翻范烦返泛凡犯钒", "fang": "方放房防访仿纺芳肪",
        "fei": "非飞费废肥肺沸啡翡", "fen": "分份粉纷愤奋氛坟芬", "feng": "风封丰峰锋逢蜂疯凤缝",
        "fiao": "瞟", "fo": "佛", "fou": "否",
        "fu": "服福付父负富复附副妇浮符扶幅府腐赋夫辅傅辐肤氟", "ga": "嘎尬", "gai": "该改盖概钙",
        "gan": "干敢感赶甘杆肝", "gang": "刚钢港岗纲缸", "gao": "高搞告稿糕膏锆",
        "ge": "个各格歌哥隔割革葛鸽阁铬戈胳镉", "gei": "给", "gen": "跟根艮",
        "geng": "更耕耿梗", "gong": "工公共功供攻宫弓恭贡汞", "gou": "够狗购构沟钩苟",
        "gu": "古股鼓故顾骨估孤谷固姑钴", "gua": "挂瓜刮寡卦", "guai": "怪乖拐",
        "guan": "关管馆观官惯罐冠", "guang": "光广逛框", "gui": "贵归规鬼柜桂跪龟轨瑰硅",
        "gun": "滚棍", "guo": "过国果锅郭裹", "ha": "哈蛤",
        "hai": "还海孩害咳亥", "han": "汉韩含汗喊寒函旱憾涵", "hang": "行航杭巷",
        "hao": "好号耗豪浩毫嚎皓蚝", "he": "和何合喝河核盒贺荷鹤", "hei": "黑嘿",
        "hen": "很狠恨痕", "heng": "横衡恒哼", "hong": "红宏洪轰虹烘鸿哄",
        "hou": "后候厚吼猴喉", "hu": "户护互湖虎糊忽壶呼弧狐胡葫", "hua": "话花华化划画滑哗",
        "huai": "坏怀淮槐", "huan": "换还欢环缓患幻唤焕", "huang": "黄皇荒慌晃谎凰煌",
        "hui": "会回汇惠辉灰挥悔毁慧徽恢烩彗", "hun": "婚混魂昏荤馄", "huo": "活火货获或惑祸伙霍豁",
        "ji": "机及几记级计急集技极鸡积激寄纪迹季寂既吉疾籍际绩基济击圾肌己玑辑稽嫉", "jia": "家加价假甲架嫁嘉夹佳驾伽钾", "jian": "见件间建简检减键渐坚肩监健剑兼剪荐煎捡鉴舰尖箭",
        "jiang": "将讲江奖降酱姜僵疆浆", "jiao": "叫教交角脚较焦骄胶缴觉饺浇娇郊轿", "jie": "接结节姐解借介届杰洁截界街戒捷揭阶睫",
        "jin": "今进金近仅紧尽津斤禁劲锦晋巾筋", "jing": "经京精景静境镜警敬净径竟晶井惊竞睛", "jiong": "窘炯",
        "jiu": "就九久酒救旧究纠舅揪灸", "ju": "据局举句具聚距巨拒剧菊居俱鞠橘", "juan": "卷捐倦绢娟眷",
        "jue": "决觉绝掘爵倔角", "jun": "军均君俊菌峻骏", "ka": "卡咖喀咔",
        "kai": "开凯慨楷", "kan": "看刊砍坎堪勘", "kang": "康抗扛炕慷",
        "kao": "考靠烤拷", "ke": "可科客克课刻渴壳颗咳柯", "kei": "刻",
        "ken": "肯啃恳", "keng": "坑吭", "kong": "空孔控恐",
        "kou": "口扣寇抠", "ku": "库哭苦酷裤枯窟", "kua": "夸跨垮挎胯",
        "kuai": "快块筷侩", "kuan": "款宽髋", "kuang": "况狂框矿旷筐",
        "kui": "亏馈愧葵魁溃窥", "kun": "困昆捆坤", "kuo": "扩括阔廓",
        "la": "拉啦辣腊喇垃", "lai": "来赖莱癞铼徕", "lan": "蓝兰拦篮懒烂滥栏览澜",
        "lang": "浪朗郎狼廊榔", "lao": "老劳牢捞姥酪烙", "le": "了乐勒肋",
        "lei": "类累雷泪垒磊蕾肋", "leng": "冷愣棱", "li": "里力立利李理礼历离丽例粒莉黎厉励梨吏璃",
        "lia": "俩", "lian": "连联脸练恋链廉莲帘怜炼", "liang": "两量亮良凉梁粮辆谅",
        "liao": "聊料了疗辽僚廖撩", "lie": "列烈猎裂劣", "lin": "林临邻淋琳磷麟鳞赁",
        "ling": "零灵领另令龄铃凌陵玲菱聆", "liu": "六流留刘柳溜瘤硫浏熘", "lo": "咯",
        "long": "龙隆笼聋垄拢陇", "lou": "楼漏露搂陋篓", "lu": "路录陆卢露炉鲁鹿绿卤碌芦",
        "luan": "乱卵峦孪", "lue": "略掠", "lun": "论轮伦沦",
        "luo": "落罗络洛裸螺逻骆萝锣", "lv": "绿律旅虑吕滤屡铝率驴氯", "ma": "吗妈马麻骂码玛抹",
        "mai": "买卖麦迈埋脉霾", "man": "满慢漫曼蛮馒瞒蔓", "mang": "忙盲芒茫莽",
        "mao": "毛猫冒帽茂矛贸卯", "me": "么", "mei": "没美每妹梅媒煤眉霉枚玫魅镁",
        "men": "们门闷扪焖", "meng": "梦蒙猛盟孟萌檬锰", "mi": "米迷密蜜秘觅谜眯弥",
        "mian": "面免棉绵眠勉缅", "miao": "秒妙苗描庙瞄渺", "mie": "灭蔑咩",
        "min": "民敏闽闵悯皿", "ming": "明名命鸣铭冥茗", "miu": "谬",
        "mo": "末莫模磨墨默摸膜魔陌沫漠馍摩茉", "mou": "某谋牟眸", "mu": "目母木幕慕墓牧穆亩牡沐钼",
        "na": "那拿哪纳娜钠呐捺", "nai": "奶耐乃奈", "nan": "南男难楠喃",
        "nang": "囊馕", "nao": "脑闹恼挠瑙", "ne": "呢讷",
        "nei": "内哪馁", "nen": "嫩", "neng": "能",
        "ni": "你尼泥逆腻拟倪妮铌", "nian": "年念粘碾撵黏捻", "niang": "娘酿",
        "niao": "鸟尿袅", "nie": "捏涅聂孽镍", "nin": "您",
        "ning": "宁凝拧柠泞", "niu": "牛扭钮纽妞", "nong": "农弄浓脓",
        "nou": "耨", "nu": "怒努奴", "nuan": "暖",
        "nue": "虐疟", "nuo": "诺挪懦糯", "nv": "女",
        "o": "哦噢", "ou": "欧偶呕鸥殴", "pa": "怕爬趴啪帕扒",
        "pai": "排牌派拍徘湃", "pan": "判盘盼攀潘畔磐", "pang": "旁胖庞膀彷螃乓",
        "pao": "跑泡炮抛袍咆", "pei": "配陪赔培佩裴沛", "pen": "喷盆",
        "peng": "朋碰鹏彭棚蓬膨捧澎篷硼", "pi": "批皮疲脾屁辟披劈啤痞霹铍", "pian": "片篇偏骗扁翩",
        "piao": "票飘漂瓢嫖", "pie": "瞥撇", "pin": "品拼贫频聘拚",
        "ping": "平评瓶屏萍乒坪凭苹", "po": "破婆坡泼颇迫魄", "pou": "剖裒",
        "pu": "普铺扑蒲谱朴葡菩瀑浦", "qi": "起其期七气器齐奇骑棋旗企启弃泣欺栖汽妻戚漆契祈麒淇岐", "qia": "恰卡掐洽",
        "qian": "前钱千签浅欠牵潜谦迁铅乾歉嵌", "qiang": "强抢墙枪腔羌呛蔷", "qiao": "桥巧敲瞧悄俏乔鞘翘侨撬跷峭",
        "qie": "切且窃怯茄锲", "qin": "亲勤琴侵钦芹擒秦寝禽", "qing": "请情清青轻庆晴倾卿擎",
        "qiong": "穷琼穹", "qiu": "求秋球邱丘囚酋裘", "qu": "去取区曲趣驱屈渠娶觑躯趋",
        "quan": "全权泉圈劝券拳犬诠", "que": "却确缺雀瘸鹊", "qun": "群裙",
        "ran": "然燃染冉", "rang": "让壤嚷攘", "rao": "绕扰饶娆",
        "re": "热惹", "ren": "人任认忍仁韧刃纫妊", "reng": "仍扔",
        "ri": "日", "rong": "容荣融绒蓉溶熔戎冗", "rou": "肉柔揉糅蹂",
        "ru": "如入儒乳辱茹汝褥", "rua": "挼", "ruan": "软阮",
        "rui": "瑞锐睿蕊芮", "run": "润闰", "ruo": "若弱诺",
        "sa": "撒洒萨飒", "sai": "赛塞腮鳃", "san": "三散伞叁",
        "sang": "桑嗓丧", "sao": "扫嫂骚搔臊", "se": "色瑟涩塞",
        "sen": "森", "seng": "僧", "sha": "沙杀傻啥纱厦刹煞砂鲨",
        "shai": "晒筛骰", "shan": "山善单闪扇衫珊删陕杉擅膳", "shang": "上商伤赏尚裳晌",
        "shao": "少绍烧稍哨勺邵芍韶", "she": "社设射舍蛇涉舌奢赦摄", "shei": "谁",
        "shen": "深身神审申伸慎沈肾什绅渗砷", "sheng": "生声省胜升盛圣绳牲剩笙", "shi": "是时事十使市式试师实识史诗失石施湿尸始势食室视士释狮适示蚀饰驶世拾誓",
        "shou": "手受首收售瘦守寿兽授狩", "shu": "书数输属树熟术述舒束鼠薯叔殊暑梳蔬淑枢", "shua": "刷耍唰",
        "shuai": "帅衰摔甩", "shuan": "栓拴涮", "shuang": "双爽霜孀",
        "shui": "水睡税谁", "shun": "顺瞬吮舜", "shuo": "说硕朔烁哆",
        "si": "四思死司丝似私寺撕斯肆嗣饲蛳锶", "song": "送松宋颂诵耸讼", "sou": "搜艘嗽擞馊嗖",
        "su": "速诉苏素宿俗肃酥塑粟", "suan": "算酸蒜", "sui": "随岁碎虽遂髓穗隧隋",
        "sun": "孙损笋榫", "suo": "所索锁缩梭琐唆", "ta": "他她它塔踏塌榻拓獭",
        "tai": "太台态泰抬胎汰苔钛", "tan": "谈探坦叹滩摊贪坛弹摊潭痰碳钽毯", "tang": "堂唐糖躺汤烫倘塘棠膛",
        "tao": "套逃讨桃陶涛淘掏葡萄", "te": "特忒忑", "tei": "忒",
        "teng": "腾疼藤誊", "ti": "体提题替踢梯蹄啼剃涕屉嚏", "tian": "天田甜填添舔恬腆",
        "tiao": "条跳调挑迢眺", "tie": "铁贴帖", "ting": "听停庭挺厅亭廷艇汀",
        "tong": "同通统痛童桶筒铜桐彤", "tou": "头投透偷骰", "tu": "图土突途涂徒吐兔秃屠凸",
        "tuan": "团湍抟", "tui": "推退腿褪颓蜕", "tun": "吞屯臀囤豚饨",
        "tuo": "托脱拖妥拓驼陀唾椭", "wa": "哇挖娃袜蛙瓦洼", "wai": "外歪崴",
        "wan": "万完晚碗湾弯玩顽挽腕丸", "wang": "王网往忘望旺汪亡妄", "wei": "为位未维微威味围尾伟委危卫喂谓慰胃巍违唯",
        "wen": "问文闻温稳吻纹蚊雯", "weng": "翁嗡瓮", "wo": "我握窝沃蜗卧涡",
        "wu": "五无物误屋舞武悟雾吾吴乌污伍午务勿巫侮钨", "xi": "西系喜习细希息洗席戏吸惜稀悉锡膝熄溪牺夕昔袭媳熙析嘻硒", "xia": "下夏虾瞎侠霞峡辖吓",
        "xian": "先线现县显险献限鲜闲贤弦陷仙嫌咸纤宪羡掀", "xiang": "想向项相乡香像象享祥详翔巷响箱镶厢", "xiao": "小笑校消效晓销萧宵孝啸潇逍骁淆",
        "xie": "谢写些鞋协斜卸泄械蟹歇邪胁屑携", "xin": "新心信辛欣馨鑫薪芯衅锌", "xing": "行性形星兴幸醒型姓刑杏腥猩",
        "xiong": "熊胸雄凶匈兄汹", "xiu": "修秀休袖羞绣锈嗅朽", "xu": "需许续序虚绪徐蓄叙旭絮须嘘墟",
        "xuan": "选宣旋玄悬轩炫喧绚", "xue": "学雪血穴靴薛削", "xun": "寻讯训迅询循巡勋熏旬驯汛逊薰",
        "ya": "呀压牙雅亚押芽涯鸭崖哑轧讶", "yan": "眼言严演验颜烟沿盐延研厌艳雁岩炎阎掩燕焉彦淹宴", "yang": "样阳洋杨养扬仰氧痒央羊秧漾殃鸯",
        "yao": "要药摇邀腰遥咬耀姚瑶窑妖谣肴钥舀曜", "ye": "也业夜页野爷液叶耶咽椰冶曳", "yi": "一以已意医衣易议亿艺异宜移椅疑乙译毅遗逸依义益忆姨亦役翼溢怡倚仪铱",
        "yin": "因音引银印阴饮隐殷尹姻吟茵淫瘾", "ying": "应英影迎营赢硬映鹰盈婴樱莹萤颖", "yo": "哟唷",
        "yong": "用永勇拥涌泳庸咏踊雍佣", "you": "有又由油游友优右幼忧邮悠诱佑幽尤柚釉犹鱿", "yu": "于与语育玉遇余预雨鱼欲誉寓渔愉愚宇羽域喻郁予愈狱浴御屿娱瑜",
        "yuan": "元原远员园愿源圆缘援袁怨渊院冤猿", "yue": "月越约阅乐悦岳粤跃钥", "yun": "云运允晕韵孕匀耘陨蕴",
        "za": "杂砸咋匝", "zai": "在再载灾栽宰仔", "zan": "咱赞攒暂簪昝",
        "zang": "脏藏葬赃臧", "zao": "早造遭燥枣灶澡躁凿糟噪蚤", "ze": "则责择泽啧",
        "zei": "贼", "zen": "怎", "zeng": "增赠曾憎锃",
        "zha": "扎炸诈渣眨闸栅榨乍", "zhai": "摘宅窄债斋寨", "zhan": "站战展占沾粘斩盏栈颤绽詹",
        "zhang": "长张章账涨掌丈仗障帐彰樟瘴胀", "zhao": "找照招朝赵兆罩召沼昭肇", "zhe": "这者折哲遮浙辙蔗辄",
        "zhei": "这", "zhen": "真镇针珍震振诊枕阵贞甄侦斟臻", "zheng": "正整证政争征郑挣蒸症睁帧筝怔铮",
        "zhi": "之只知直指至制质值职置志纸智支织止致治执植脂肢汁枝秩殖滞峙掷炙址趾", "zhong": "中种重终钟众忠肿仲盅衷锺", "zhou": "周州洲粥皱骤宙轴咒舟肘帚",
        "zhu": "主住注助祝著猪竹筑珠株煮柱驻蛛铸诸逐嘱拄伫蛀", "zhua": "抓爪", "zhuai": "拽",
        "zhuan": "转专传赚砖撰篆馔", "zhuang": "装状壮庄撞妆桩幢", "zhui": "追坠缀锥赘",
        "zhun": "准谆", "zhuo": "桌着捉卓浊拙酌琢灼啄镯", "zi": "子自字资紫仔姿咨滋籽淄梓孜",
        "zong": "总宗综纵踪棕鬃粽", "zou": "走奏揍邹陬", "zu": "组足族祖租阻卒诅",
        "zuan": "钻攥纂", "zui": "最嘴罪醉咀", "zun": "尊遵樽",
        "zuo": "做作左坐座昨佐琢凿柞",
    ]

    /// 常用词表（9525 条，格式 全拼=词@词频，
    /// 按词频降序；与安卓 ImeDictionary 同一张表）。
    static let bigWords: [String] = [
        "nihao=你好@98 rongyao=荣耀@98 shouji=手机@96 xiexie=谢谢@96 duoshaoqian=多少钱@96 haode=好的@95 weixin=微信@95 " +
        "zhongguo=中国@95 rongyaoshouji=荣耀手机@95 anquan=安全@94 anzhuan=安装@94 anzhuang=安装@94 baoxiu=保修@94 " +
        "bijiao=比较@94 bushi=不是@94 chifan=吃饭@94 daohuo=到货@94 dasuan=打算@94 dianchang=店长@94 dianchi=电池@94 " +
        "dianhua=电话@94 diannao=电脑@94 dianzhang=店长@94 difang=地方@94 dingdan=订单@94 dizhi=地址@94 dongxi=东西@94 " +
        "duide=对的@94 duoshao=多少@94 erji=耳机@94 erjishou=二手@94 fangbian=方便@94 fangfa=方法@94 fapiao=发票@94 " +
        "feichang=非常@94 fenqi=分期@94 fukuan=付款@94 gongxi=恭喜@94 gongzuo=工作@94 gujia=估价@94 guobu=国补@94 " +
        "hetong=合同@94 huabei=花呗@94 huasuan=划算@94 huijia=回家@94 huishou=回收@94 huodong=活动@94 jiage=价格@94 " +
        "jiandan=简单@94 jiankang=健康@94 jianyi=建议@94 jieguo=结果@94 jieshao=介绍@94 jingchang=经常@94 jintian=今天@94 " +
        "juede=觉得@94 jueding=决定@94 kehu=客户@94 keneng=可能@94 keyi=可以@94 kuaichong=快充@94 kuaile=快乐@94 " +
        "kucun=库存@94 laoban=老板@94 mafan=麻烦@94 mashang=马上@94 meiyou=没有@94 mendian=门店@94 mianfei=免费@94 " +
        "mianxi=免息@94 mingtian=明天@94 nali=哪里@94 neicun=内存@94 nimen=你们@94 paizhao=拍照@94 peizhi=配置@94 " +
        "pengyou=朋友@94 pianyi=便宜@94 pingban=平板@94 pingmu=屏幕@94 qingwen=请问@94 quanbu=全部@94 quanxin=全新@94 " +
        "quehuo=缺货@94 shaodeng=稍等@94 shengri=生日@94 shenme=什么@94 shide=是的@94 shihou=时候@94 shijian=时间@94 " +
        "shiqing=事情@94 shiyong=使用@94 shoubiao=手表@94 shoufu=首付@94 shouhou=售后@94 shuijiao=睡觉@94 tamen=他们@94 " +
        "tebie=特别@94 tiemo=贴膜@94 tuijian=推荐@94 tuikuan=退款@94 wanan=晚安@94 wenti=问题@94 women=我们@94 " +
        "woxiang=我想@94 xiangyao=想要@94 xianhuo=现货@94 xianzai=现在@94 xihuan=喜欢@94 xuanze=选择@94 xuhang=续航@94 " +
        "xuyao=需要@94 yangji=样机@94 yijing=已经@94 yinggai=应该@94 yiqi=一起@94 youhui=优惠@94 yuanyin=原因@94 " +
        "yuanzhuang=原装@94 yuyue=预约@94 zaijian=再见@94 zaima=在吗@94 zenme=怎么@94 zhege=这个@94 zhende=真的@94 " +
        "zhengpin=正品@94 zhengzai=正在@94 zhidao=知道@94 zhongyao=重要@94 zhuyi=注意@94 ziji=自己@94 ziti=自提@94 " +
        "zuotian=昨天@94 bukeqi=不客气@94 chongdianqi=充电器@94 daoshoujia=到手价@94 duibuqi=对不起@94 ganghuamo=钢化膜@94 " +
        "meiguanxi=没关系@94 meiwenti=没问题@94 nihaoma=你好吗@94 shenfenzheng=身份证@94 shoujike=手机壳@94 weishenme=为什么@94 " +
        "woxiangmai=我想买@94 yunshanfu=云闪付@94 zaoshanghao=早上好@94 buhaoyisi=不好意思@94 yijiuhuanxin=以旧换新@94 " +
        "danshi=但是@93 haishi=还是@93 nage=那个@93 ranhou=然后@93 ruguo=如果@93 suoyi=所以@93 yiding=一定@93 yinwei=因为@93 " +
        "yixia=一下@93 zhekuan=这款@93 zheli=这里@93 zheyang=这样@93 zuihou=最后@93 dadianhua=打电话@93 dengyixia=等一下@93 " +
        "shibushi=是不是@93 xiexieni=谢谢你@93 youmeiyou=有没有@93 zhidaole=知道了@93 zhifubao=支付宝@93 baibai=拜拜@92 " +
        "beijing=北京@92 bixu=必须@92 buguo=不过@92 chaoshi=超市@92 dache=打车@92 dajia=大家@92 dakai=打开@92 daole=到了@92 " +
        "daoliao=到了@92 denglu=登录@92 ditie=地铁@92 erqie=而且@92 gangcai=刚才@92 ganggang=刚刚@92 gongsi=公司@92 " +
        "haochi=好吃@92 haokan=好看@92 hongbao=红包@92 huanying=欢迎@92 huozhe=或者@92 jixu=继续@92 kaishi=开始@92 " +
        "kaixin=开心@92 kuaidi=快递@92 meishi=没事@92 mima=密码@92 nali=那里@92 name=那么@92 qiche=汽车@92 queding=确定@92 " +
        "queren=确认@92 saoma=扫码@92 shangban=上班@92 shanghai=上海@92 shipin=视频@92 tianqi=天气@92 tongzhi=通知@92 " +
        "waimai=外卖@92 wancheng=完成@92 xiaban=下班@92 xiaoxi=消息@92 xiaoxin=小心@92 xiwang=希望@92 xuexiao=学校@92 " +
        "yiban=一般@92 yici=一次@92 yidian=一点@92 yihou=以后@92 yihui=一会@92 yiqian=以前@92 yixie=一些@92 yiyang=一样@92 " +
        "yizhi=一直@92 youxi=游戏@92 zhanghao=账号@92 zhebian=这边@92 zheci=这次@92 zheme=这么@92 zhengchang=正常@92 " +
        "zhexie=这些@92 zhuanzhang=转账@92 zhunbei=准备@92 zuihao=最好@92 zuijin=最近@92 faweixin=发微信@92 " +
        "faxiaoxi=发消息@92 jiaweixin=加微信@92 jiedianhua=接电话@92 keyide=可以的@92 maishouji=买手机@92 mashangdao=马上到@92 " +
        "nengbuneng=能不能@92 pengyouquan=朋友圈@92 wanshanghao=晚上好@92 xinkule=辛苦了@92 yanzhengma=验证码@92 " +
        "yaobuyao=要不要@92 zenmemai=怎么卖@92 zenmeyang=怎么样@92 dengwoyixia=等我一下@92 kebukeyi=可不可以@92 " +
        "shaodengyixia=稍等一下@92 shengrikuaile=生日快乐@92 shenmeshihou=什么时候@92 weixinzhifu=微信支付@92 " +
        "xiuxiyixia=休息一下@92 anpai=安排@91 baocun=保存@91 canting=餐厅@91 chakan=查看@91 chengdu=成都@91 chezhan=车站@91 " +
        "chile=吃了@91 chongqing=重庆@91 chumen=出门@91 danxin=担心@91 dazhe=打折@91 dianying=电影@91 dingjin=定金@91 " +
        "douyin=抖音@91 duanxin=短信@91 duojiu=多久@91 fahuo=发货@91 fangxin=放心@91 fanhui=返回@91 feiji=飞机@91 " +
        "gaoxing=高兴@91 gongjiao=公交@91 guanbi=关闭@91 guangzhou=广州@91 haimei=还没@91 haiyao=还要@91 hangzhou=杭州@91 " +
        "haoting=好听@91 haowan=好玩@91 haoya=好呀@91 haoyong=好用@91 heshui=喝水@91 houtian=后天@91 huiyi=会议@91 " +
        "huoche=火车@91 jiben=基本@91 jichang=机场@91 jidian=几点@91 jieshu=结束@91 jihua=计划@91 jinzhang=紧张@91 " +
        "jiudian=酒店@91 kunnan=困难@91 leile=累了@91 like=立刻@91 lvdian=酒店@91 nabian=那边@91 nage=哪个@91 nanguo=难过@91 " +
        "nanjing=南京@91 naxie=那些@91 nayang=那样@91 putong=普通@91 qichuang=起床@91 quxiao=取消@91 shanchu=删除@91 " +
        "shenzhen=深圳@91 shichang=市场@91 shouhuo=收货@91 shoukuan=收款@91 shufu=舒服@91 sousuo=搜索@91 suiran=虽然@91 " +
        "taobao=淘宝@91 tianjin=天津@91 tongshi=同事@91 tongyi=同意@91 tuihuo=退货@91 tupian=图片@91 wenjian=文件@91 " +
        "wuhan=武汉@91 xian=西安@91 xiayu=下雨@91 xingde=行的@91 yigong=一共@91 yinyue=音乐@91 yiyuan=医院@91 youdian=有点@91 " +
        "youkong=有空@91 youshi=有事@91 yuanyi=愿意@91 zaijia=在家@91 zaoan=早安@91 zenyang=怎样@91 zhaoji=着急@91 " +
        "zheji=着急@91 zhihou=之后@91 zhiqian=之前@91 zhuce=注册@91 zhuyao=主要@91 buyongxie=不用谢@91 chifanle=吃饭了@91 " +
        "chilema=吃了吗@91 chilesama=吃了吗@91 daojiale=到家了@91 haobuhao=好不好@91 huanshouji=换手机@91 huilaile=回来了@91 " +
        "huixiaoxi=回消息@91 kanshouji=看手机@91 kanxiaoxi=看消息@91 kuaidaole=快到了@91 mafanni=麻烦你@91 maibumai=买不买@91 " +
        "maidongxi=买东西@91 mashanghao=马上好@91 mashanglai=马上来@91 mingtianjian=明天见@91 wanshouji=玩手机@91 " +
        "xinyongka=信用卡@91 yinhangka=银行卡@91 yinxingka=银行卡@91 huanyingguanglin=欢迎光临@91 xinniankuaile=新年快乐@91 " +
        "zhuyianquan=注意安全@91 changsha=长沙@90 chazhao=查找@90 cuxiao=促销@90 dianyuan=店员@90 ele=饿了@90 haihui=还会@90 " +
        "haipa=害怕@90 haohe=好喝@90 hecha=喝茶@90 huanhuo=换货@90 jidong=激动@90 jingdong=京东@90 kunle=困了@90 " +
        "maicai=买菜@90 meichi=没吃@90 meikong=没空@90 meituan=美团@90 naci=那次@90 naxie=哪些@90 qiantian=前天@90 " +
        "qiguai=奇怪@90 qingdao=青岛@90 ruhe=如何@90 shangxin=伤心@90 shengqi=生气@90 suzhou=苏州@90 taoyan=讨厌@90 " +
        "teshu=特殊@90 tianjia=添加@90 tijiao=提交@90 tuichu=退出@90 wuliao=无聊@90 xiamen=厦门@90 xiugai=修改@90 " +
        "yibian=一边@90 yibian=一遍@90 youqu=有趣@90 yuding=预订@90 zhengzhou=郑州@90 ziliao=资料@90 zuohao=做好@90 " +
        "bushufu=不舒服@90 chuqule=出去了@90 duibudui=对不对@90 fadingwei=发定位@90 fadizhi=发地址@90 fashipin=发视频@90 " +
        "fatupian=发图片@90 fayuyin=发语音@90 gongzhonghao=公众号@90 guadianhua=挂电话@90 guibugui=贵不贵@90 " +
        "huitoujian=回头见@90 jiahaoyou=加好友@90 laibulai=来不来@90 maishouji=卖手机@90 pinduoduo=拼多多@90 qubuqu=去不去@90 " +
        "shuiyijue=睡一觉@90 xiaochengxu=小程序@90 xingbuxing=行不行@90 xiushouji=修手机@90 zailushang=在路上@90 " +
        "zaipianyi=再便宜@90 daraoyixia=打扰一下@90 haojiubujian=好久不见@90 bingle=病了@89 dalian=大连@89 fuzhou=福州@89 " +
        "hefei=合肥@89 huzhao=护照@89 jiade=假的@89 jingya=惊讶@89 kele=渴了@89 kuaishou=快手@89 kunming=昆明@89 " +
        "lengle=冷了@89 manzou=慢走@89 rele=热了@89",
        "shenyang=沈阳@89 shifou=是否@89 shihui=实惠@89 touteng=头疼@89 eleme=饿了么@89 ganmaole=感冒了@89 haerbin=哈尔滨@89 " +
        "hekafei=喝咖啡@89 jiashizheng=驾驶证@89 maiyifu=买衣服@89 tingyuyin=听语音@89 zaidianli=在店里@89 zaigongsi=在公司@89 " +
        "chanpin=产品@88 guiyang=贵阳@88 haikou=海口@88 haiyou=还有@88 hongse=红色@88 jiebei=借呗@88 kuaisu=快速@88 " +
        "laoshi=老师@88 nanning=南宁@88 rongyi=容易@88 sanya=三亚@88 weixiu=维修@88 xiaoshou=销售@88 xuesheng=学生@88 " +
        "zhekou=折扣@88 duziteng=肚子疼@88 fashaole=发烧了@88 xingshizheng=行驶证@88 pianyidian=便宜一点@88 wulumuqi=乌鲁木齐@88 " +
        "baba=爸爸@87 baitiao=白条@87 bangmang=帮忙@87 bangzhu=帮助@87 chuqu=出去@87 congming=聪明@87 didi=弟弟@87 " +
        "ganxie=感谢@87 gege=哥哥@87 guanglin=光临@87 haizi=孩子@87 huilai=回来@87 jiejie=姐姐@87 jinlai=进来@87 lasa=拉萨@87 " +
        "likai=离开@87 mama=妈妈@87 meimei=妹妹@87 nuli=努力@87 piaoliang=漂亮@87 renmen=人们@87 shangche=上车@87 " +
        "shangdian=商店@87 shangwu=上午@87 taiyang=太阳@87 wanshang=晚上@87 xiawu=下午@87 xingqi=星期@87 xingxing=星星@87 " +
        "yinhang=银行@87 yuefen=月份@87 yueliang=月亮@87 zaoshang=早上@87 zhongwu=中午@87 baogao=报告@86 baozheng=保证@86 " +
        "bieji=别急@86 chaochong=超充@86 chengji=成绩@86 chexiao=撤销@86 chongdian=充电@86 chongqi=重启@86 cunchu=存储@86 " +
        "daojia=到家@86 dengdeng=等等@86 dianshi=电视@86 diaohuo=调货@86 fangzu=房租@86 fouze=否则@86 fuzhi=复制@86 " +
        "gengxin=更新@86 genjin=跟进@86 gongzi=工资@86 guanji=关机@86 huanji=换机@86 huifang=回访@86 huyan=护眼@86 " +
        "jiangjin=奖金@86 jianqie=剪切@86 jiaoshi=教师@86 jiezhe=接着@86 kaiji=开机@86 kankan=看看@86 kaoshi=考试@86 " +
        "leisi=累死@86 lingdao=领导@86 maozi=帽子@86 meinv=美女@86 meiqi=煤气@86 nahuo=拿货@86 nakuan=那款@86 ninhao=您好@86 " +
        "nvshi=女士@86 paishe=拍摄@86 peijian=配件@86 peise=配色@86 qianbao=钱包@86 qianming=签名@86 qici=其次@86 " +
        "qijian=旗舰@86 qumai=去买@86 ruanjian=软件@86 shanchong=闪充@86 shangchuan=上传@86 shebei=设备@86 " +
        "shengqian=省钱@86 shenti=身体@86 shishi=试试@86 shishihua=实话@86 shouhuan=手环@86 shouju=收据@86 shouxian=首先@86 " +
        "shuaige=帅哥@86 shubao=书包@86 shuidian=水电@86 shunbian=顺便@86 suoyou=所有@86 tijian=体检@86 tingzhi=停止@86 " +
        "wangluo=网络@86 wuxian=无线@86 xiangji=相机@86 xiangsu=像素@86 xiangxiang=想想@86 xiansheng=先生@86 xiaxue=下雪@86 " +
        "xiazai=下载@86 xiezi=鞋子@86 xinwen=新闻@86 xitong=系统@86 xuexi=学习@86 yanjing=眼镜@86 yaoqiu=要求@86 " +
        "yaoshi=钥匙@86 yeji=业绩@86 yibu=一部@86 yifu=衣服@86 yingxiang=影像@86 yinzhang=印章@86 yisheng=医生@86 " +
        "yitai=一台@86 zhantie=粘贴@86 zhaopian=照片@86 zuizhong=最终@86 butiehou=补贴后@86 chengjiaojia=成交价@86 " +
        "daoshuju=导数据@86 erweima=二维码@86 fukuanma=付款码@86 genninshuo=跟您说@86 guobuhou=国补后@86 huasuanma=划算吗@86 " +
        "huishoujia=回收价@86 jiankangdu=健康度@86 jikuaidi=寄快递@86 lianxiren=联系人@86 luodijia=落地价@86 maigeiwo=卖给我@86 " +
        "manmanlai=慢慢来@86 pianyidian=便宜点@86 qijianji=旗舰机@86 qukuaidi=取快递@86 shoujihao=手机号@86 " +
        "shoukuanma=收款码@86 shujuxian=数据线@86 tongxunlu=通讯录@86 xiexienin=谢谢您@86 youhuihou=优惠后@86 " +
        "youxiangka=优惠卡@86 zhedieping=折叠屏@86 zhidemai=值得买@86 zuipianyi=最便宜@86 dianchijiankang=电池健康@86 " +
        "guojiabutie=国家补贴@86 mianxifenqi=免息分期@86 neicunzuhe=内存组合@86 baise=白色@85 chengse=橙色@85 fense=粉色@85 " +
        "heise=黑色@85 huise=灰色@85 jinse=金色@85 lanse=蓝色@85 mubiao=目标@85 peixun=培训@85 qingse=青色@85 yanse=颜色@85 " +
        "yinse=银色@85 yuangong=员工@85 zise=紫色@85 bangnin=帮您@84 banli=办理@84 baoyou=包邮@84 buhuo=补货@84 " +
        "chaxun=查询@84 daodian=到店@84 daogou=导购@84 duanhuo=断货@84 geinin=给您@84 guanmen=关门@84 guile=贵了@84 " +
        "haigui=还贵@84 jiedai=接待@84 kaimen=开门@84 liangge=两个@84 lingqu=领取@84 meihuo=没货@84 menmian=门面@84 " +
        "mianyou=免邮@84 quhuo=取货@84 sange=三个@84 wanggou=网购@84 wozai=我在@84 xiuxi=休息@84 yige=一个@84 yingye=营业@84 " +
        "yunxing=运行@84 zailu=在路@84 zhenji=真机@84 zuijia=最佳@84 chakucun=查库存@84 fangxinba=放心吧@84 " +
        "jiujishouji=旧手机@84 nilaile=你来了@84 suipingbao=碎屏保@84 tuihuanhuo=退换货@84 youhuojia=优惠价@84 " +
        "zainali=在哪里@84 zenmezou=怎么走@84 zuiyouhui=最优惠@84 jintianjidian=今天几点@84 xitonggengxin=系统更新@84 " +
        "yingyeshijian=营业时间@84 anping=暗屏@83 banka=办卡@83 beifen=备份@83 chengjiao=成交@83 chongzhi=充值@83 " +
        "chuchang=出厂@83 daobiao=导表@83 daochu=导出@83 daoru=导入@83 dengji=登记@83 duizhang=对账@83 hedui=核对@83 " +
        "heiping=黑屏@83 huafei=话费@83 huanping=换屏@83 huaping=花屏@83 huifu=恢复@83 jiekou=接口@83 jiesuo=解锁@83 " +
        "jiezhang=结账@83 kaidan=开单@83 liangping=亮屏@83 lingji=领机@83 liuliang=流量@83 luru=录入@83 pandian=盘点@83 " +
        "qianshou=签收@83 qinghui=清灰@83 quji=取机@83 renlian=人脸@83 ribao=日报@83 shoudan=收单@83 shuangka=双卡@83 " +
        "songxiu=送修@83 suiping=碎屏@83 suoping=锁屏@83 taocan=套餐@83 tongji=统计@83 xinhao=信号@83 yanshou=验收@83 " +
        "yuebao=月报@83 zhimian=指纹@83 zhoubao=周报@83 zhuanyi=转移@83 fuwufei=服务费@83 huandianchi=换电池@83 " +
        "shoufukuan=首付款@83 huifuchuchang=恢复出厂@83 shijian=事件@81 shiyong=实用@81 shouji=首季@81 tamen=她们@81 " +
        "ayi=阿姨@78 banben=版本@78 banfa=办法@78 bangwo=帮我@78 baobao=包包@78 baobao=宝宝@78 baoguo=包裹@78 baojia=报价@78 " +
        "beizi=被子@78 benyue=本月@78 biaopei=标配@78 bingxiang=冰箱@78 biyao=必要@78 bucuo=不错@78 bufen=部分@78 " +
        "buhao=不好@78 buhui=不会@78 buneng=不能@78 butie=补贴@78 buxiang=不想@78 buxie=不谢@78 buxing=不行@78 buyao=不要@78 " +
        "buzhi=不知@78 caihong=彩虹@78 cangku=仓库@78 caozuo=操作@78 cengjing=曾经@78 changan=长按@78 chaoshi=潮湿@78 " +
        "chaping=差评@78 chengben=成本@78 chenggong=成功@78 chepai=车牌@78 chidao=迟到@78 chiyao=吃药@78 chongman=充满@78 " +
        "choujiang=抽奖@78 chuanghu=窗户@78 chuangshang=床上@78 chuanhao=串号@78 chuanyi=穿衣@78 chuchai=出差@78 " +
        "chufa=出发@78 chufang=厨房@78 chuhuo=出货@78 chulai=出来@78 chuming=出名@78 chunjie=春节@78 chuyuan=出院@78 " +
        "conglai=从来@78 daan=答案@78 dage=大哥@78 dajie=大姐@78 dalei=打雷@78 daoda=到达@78 daoshou=到手@78 daqiu=打球@78 " +
        "dazhen=打针@78 deguo=德国@78 dianan=点按@78 dianji=点击@78 dianliang=电量@78 dianti=电梯@78 dibu=底部@78 " +
        "dijia=底价@78 dingbu=顶部@78 dingding=钉钉@78 dinghao=订好@78 dingpei=顶配@78 douhao=都好@78 doushi=都是@78 " +
        "duche=堵车@78 erzi=儿子@78 faguo=法国@78 fangdou=防抖@78 fangjia=放假@78 fangjian=房间@78 fare=发热@78 " +
        "fashao=发烧@78 fatu=发图@78 fawo=发我@78 feishu=飞书@78 fumu=父母@78 fuza=复杂@78 ganjin=赶紧@78 ganmao=感冒@78 " +
        "ganzao=干燥@78 gaopei=高配@78 gengda=更大@78 gengduo=更多@78 genghao=更好@78 gengjia=更加@78 gengkuai=更快@78 " +
        "gengshao=更少@78 gouyong=够用@78 guafeng=刮风@78 guke=顾客@78 guolai=过来@78 guoqing=国庆@78 guoqu=过去@78 " +
        "guzhang=故障@78 hanguo=韩国@78 haodian=耗电@78 haoping=好评@78 henhao=很好@78 houzhi=后置@78 huadong=滑动@78 " +
        "huazhuang=化妆@78 huiyuan=会员@78 jiaban=加班@78 jiamei=加我@78 jiance=检测@78 jianchi=坚持@78 jianfei=减肥@78 " +
        "jiangwen=降温@78 jiangyao=将要@78 jianpan=键盘@78 jianshen=健身@78 jiaoban=交班@78 jiaocheng=教程@78 " +
        "jiaoni=教你@78 jiaqi=假期@78 jiating=家庭@78 jiayou=加油@78 jieri=节日@78 jieshi=解释@78 jifen=积分@78 jige=几个@78 " +
        "jihuo=激活@78 jingli=经理@78 jinhuo=进货@78 jinnian=今年@78 jinqu=进去@78 jiuji=旧机@78 jiushi=就是@78 jiuwu=九五@78 " +
        "kadun=卡顿@78 kaihui=开会@78 kandao=看到@78 kaolu=考虑@78 kefu=客服@78 keren=客人@78 kesou=咳嗽@78 keting=客厅@78 " +
        "kongqi=空气@78 kongtiao=空调@78 kuaidian=快点@78 kuaisong=快送@78 kuaiyao=快要@78 kuandai=宽带@78 kuzi=裤子@78",
        "laile=来了@78 lanya=蓝牙@78 laogong=老公@78 laopo=老婆@78 liangdu=亮度@78 liangkuai=凉快@78 lihai=厉害@78 " +
        "lingchen=凌晨@78 lingqian=零钱@78 linju=邻居@78 linshi=临时@78 lipin=礼品@78 lirun=利润@78 liuxing=流行@78 " +
        "loushang=楼上@78 louti=楼梯@78 louxia=楼下@78 lukou=路口@78 luse=绿色@78 lvyou=旅游@78 maihao=买好@78 " +
        "maizeng=买赠@78 manjian=满减@78 manman=慢慢@78 meige=每个@78 meiguo=美国@78 meihao=美好@78 miaosha=秒杀@78 " +
        "mingnian=明年@78 nainai=奶奶@78 nuanhuo=暖和@78 nver=女儿@78 ouer=偶尔@78 paiban=排班@78 paobu=跑步@78 " +
        "pindan=拼单@78 pingan=平安@78 pingjia=评价@78 qiandan=签单@78 qianzhi=前置@78 qingjia=请假@78 qingkuang=情况@78 " +
        "qingtian=晴天@78 qingxi=清晰@78 qizi=妻子@78 quankuan=全款@78 qunian=去年@78 renwei=认为@78 renzhen=认真@78 " +
        "riben=日本@78 shafa=沙发@78 shandian=闪电@78 shanghua=上滑@78 shangliang=商量@78 shangqu=上去@78 shenghuo=生活@78 " +
        "shengji=升级@78 shengwen=升温@78 shezhi=设置@78 shibai=失败@78 shifen=十分@78 shifu=师傅@78 shimao=时髦@78 " +
        "shoujia=售价@78 shoushi=手势@78 shouyin=收银@78 shuaji=刷机@78 shuangji=双击@78 shuaya=刷牙@78 shubiao=鼠标@78 " +
        "shunli=顺利@78 shuohao=说好@78 shuoming=说明@78 shushu=叔叔@78 shutou=梳头@78 siji=司机@78 siji=死机@78 " +
        "taiguo=泰国@78 tanchuang=弹窗@78 taolun=讨论@78 tesong=特送@78 tiaoshi=调试@78 ticheng=提成@78 tiehao=贴好@78 " +
        "tihuo=提货@78 tingche=停车@78 tingdao=听到@78 tiqian=提前@78 tishi=提示@78 tongcheng=同城@78 tongshi=同时@78 " +
        "tongxue=同学@78 tousu=投诉@78 tuangou=团购@78 tubiao=图标@78 waigong=外公@78 waipo=外婆@78 wanban=晚班@78 " +
        "wandian=晚点@78 wanfan=晚饭@78 wazi=袜子@78 weikuan=尾款@78 wendang=文档@78 wendu=温度@78 woshi=卧室@78 " +
        "woyao=我要@78 wuan=午安@78 wufan=午饭@78 wumai=雾霾@78 xiahua=下滑@78 xialai=下来@78 xiangdang=相当@78 " +
        "xiangfa=想法@78 xianjia=现价@78 xianjin=现金@78 xiaoguo=效果@78 xiaojie=小姐@78 xiaoliang=销量@78 xiaoqu=小区@78 " +
        "xilian=洗脸@78 xingfu=幸福@78 xinji=新机@78 xinpian=芯片@78 xinren=新人@78 xiwan=洗碗@78 xizao=洗澡@78 " +
        "xuanhao=选好@78 yanbao=延保@78 yangtai=阳台@78 yehao=也好@78 yejing=夜景@78 yeli=夜里@78 yexiao=夜宵@78 yeye=爷爷@78 " +
        "yiban=一半@78 yijian=意见@78 yingguo=英国@78 yingjian=硬件@78 yingyong=应用@78 yintian=阴天@78 yixiang=意向@78 " +
        "yizi=椅子@78 yongyuan=永远@78 youbian=右边@78 youhua=右滑@78 youhuo=有货@78 youming=有名@78 youshang=右上@78 " +
        "youxia=右下@78 youxiu=优秀@78 youyong=游泳@78 yuandan=元旦@78 yuanjia=原价@78 yuegong=月供@78 yuehao=约好@78 " +
        "yuenan=越南@78 yundong=运动@78 zanshi=暂时@78 zaoban=早班@78 zaodao=早到@78 zaofan=早饭@78 zengpin=赠品@78 " +
        "zengsong=赠送@78 zhangfu=丈夫@78 zhanji=展机@78 zhendong=震动@78 zhentou=枕头@78 zhibo=直播@78 zhiwen=指纹@78 " +
        "zhongjian=中间@78 zhongqiu=中秋@78 zhoumo=周末@78 zhounian=周年@78 zhuanghao=装好@78 zhuguan=主管@78 zhuni=祝你@78 " +
        "zhunshi=准时@78 zhuomian=桌面@78 zhuozi=桌子@78 zhuren=主人@78 zhushe=主摄@78 zhuyuan=住院@78 zixi=仔细@78 " +
        "zuida=最大@78 zuidi=最低@78 zuiduo=最多@78 zuigao=最高@78 zuikuai=最快@78 zuiman=最慢@78 zuishao=最少@78 " +
        "zuixiao=最小@78 zuiyuan=最远@78 zuobian=左边@78 zuofan=做饭@78 zuohua=左滑@78 zuoshang=左上@78 zuoxia=左下@78 " +
        "baoxiuqi=保修期@78 bijiben=笔记本@78 buhuozhong=补货中@78 chabuduo=差不多@78 chayixia=查一下@78 chongdianbao=充电宝@78 " +
        "chuliqi=处理器@78 cunchuban=存储版@78 dabuda=大不大@78 dabufen=大部分@78 daohuole=到货了@78 daolema=到了吗@78 " +
        "diyige=第一个@78 duobuduo=多不多@78 fageini=发给你@78 faguolai=发过来@78 fahuole=发货了@78 fangbianma=方便吗@78 " +
        "faxinxia=发信息@78 fenbianlv=分辨率@78 fuwuyuan=服务员@78 guiyidian=贵一点@78 haomeihao=好没好@78 honglvdeng=红绿灯@78 " +
        "houtiandao=后天到@78 huasuanjia=划算价@78 huiyuanka=会员卡@78 huodongjia=活动价@78 huyanping=护眼屏@78 " +
        "jinianri=纪念日@78 jintianfa=今天发@78 kanyixia=看一下@78 kenengshi=可能是@78 kuaichongtou=快充头@78 " +
        "kuaidiyuan=快递员@78 kucunliang=库存量@78 luyouqi=路由器@78 meiyisi=没意思@78 mingtianda=明天达@78 " +
        "mingtiandao=明天到@78 nanpengyou=男朋友@78 neicunban=内存版@78 nvpengyou=女朋友@78 qijianban=旗舰版@78 " +
        "quanbuhao=全部好@78 shanggeyue=上个月@78 shexiangtou=摄像头@78 shishikan=试试看@78 shoudaole=收到了@78 " +
        "shouhuoyuan=售货员@78 shuaxinlv=刷新率@78 shuilema=睡了吗@78 suanyixia=算一下@78 suipingxian=碎屏险@78 " +
        "tiaoxingma=条形码@78 tiyanji=体验机@78 waimaiyuan=外卖员@78 weishengjian=卫生间@78 wohaole=我好了@78 " +
        "xiageyue=下个月@78 xianshiqi=显示器@78 xiaobuxiao=小不小@78 xiaoxindian=小心点@78 xingjiabi=性价比@78 " +
        "xingqiji=星期几@78 xinjiapo=新加坡@78 xiwangni=希望你@78 xiyiji=洗衣机@78 yinggaishi=应该是@78 yingyeting=营业厅@78 " +
        "youhuijia=优惠价@78 youhuili=优惠力@78 youhuiquan=优惠券@78 youkongma=有空吗@78 youshihou=有时候@78 youyisi=有意思@78 " +
        "yuanbuyuan=远不远@78 yudingzhong=预订中@78 yuelaiyue=越来越@78 zajindan=砸金蛋@78 zenmeban=怎么办@78 " +
        "zenmeshuo=怎么说@78 zhongguoren=中国人@78 zhuyidian=注意点@78 bijiaoyixia=比较一下@78 dianchirongliang=电池容量@78 " +
        "gongxifacai=恭喜发财@78 jishenneicun=机身内存@78 malaixiya=马来西亚@78 mianbushibie=面部识别@78 nizaiganma=你在干嘛@78 " +
        "pinganshunli=平安顺利@78 pingbandiannao=平板电脑@78 qiyeweixin=企业微信@78 renlianshibie=人脸识别@78 " +
        "saomazhifu=扫码支付@78 shaohoubangni=稍后帮你@78 shenmeyisi=什么意思@78 shipintonghua=视频通话@78 " +
        "shuakazhifu=刷卡支付@78 songhuoshangmen=送货上门@78 wanshiruyi=万事如意@78 weishenmene=为什么呢@78 " +
        "wohuilaile=我回来了@78 yilupingan=一路平安@78 yunxingneicun=运行内存@78 yuyintonghua=语音通话@78 " +
        "zaodianxiuxi=早点休息@78 zhinengshoubiao=智能手表@78 zuidiyouhui=最低优惠@78 biaozhun=标准@76 ceshi=测试@76 " +
        "changshi=尝试@76 chuli=处理@76 chuxian=出现@76 dianzi=电子@76 falv=法律@76 fangqi=放弃@76 fasheng=发生@76 " +
        "faxian=发现@76 fuwu=服务@76 gaosu=告诉@76 guize=规则@76 guojia=国家@76 huaiyi=怀疑@76 huida=回答@76 jiancha=检查@76 " +
        "jiaoyu=教育@76 jiejue=解决@76 jingji=经济@76 jishu=技术@76 kexue=科学@76 lianxi=联系@76 liaojie=了解@76 " +
        "nanshou=难受@76 qingsong=轻松@76 renmin=人民@76 rensheng=人生@76 shehui=社会@76 shuju=数据@76 wenhua=文化@76 " +
        "xiangxin=相信@76 xinxi=信息@76 zhengfu=政府@76 zhiliang=质量@76 zhineng=智能@76 baijiu=白酒@75 baozi=包子@75 " +
        "caomei=草莓@75 chengzi=橙子@75 guanggao=广告@75 guanli=管理@75 hongjiu=红酒@75 huntun=馄饨@75 jiaozi=饺子@75 " +
        "jiemei=姐妹@75 jirou=鸡肉@75 kafei=咖啡@75 mantou=馒头@75 miantiao=面条@75 mifan=米饭@75 naicha=奶茶@75 " +
        "niunai=牛奶@75 niurou=牛肉@75 pijiu=啤酒@75 pingguo=苹果@75 pinpai=品牌@75 putao=葡萄@75 qinren=亲人@75 " +
        "shucai=蔬菜@75 shuiguo=水果@75 tuiguang=推广@75 xiangjiao=香蕉@75 xigua=西瓜@75 xingxiang=形象@75 xiongdi=兄弟@75 " +
        "xuanchuan=宣传@75 yinliao=饮料@75 yunying=运营@75 zhengce=政策@75 zhurou=猪肉@75 dianfanbao=电饭煲@75 " +
        "jinghuaqi=净化器@75 kuangquanshui=矿泉水@75 reshuiqi=热水器@75 saodiji=扫地机@75 weiboliu=微波炉@75 baoxian=保险@74 " +
        "beibao=背包@74 bingjia=病假@74 chedai=车贷@74 cheku=车库@74 duanlian=锻炼@74 fangdai=房贷@74 jingdian=景点@74 " +
        "lanqiu=篮球@74 menpiao=门票@74 nianjia=年假@74 qianzheng=签证@74 shebao=社保@74 shengdan=圣诞@74 shijia=事假@74 " +
        "tuixiu=退休@74 wuye=物业@74 xingli=行李@74 yanglao=养老@74 yiliao=医疗@74 yujia=瑜伽@74 yusan=雨伞@74 zuqiu=足球@74 " +
        "gongjijin=公积金@74 pingpangqiu=乒乓球@74 qingrenjie=情人节@74 tingchechang=停车场@74 xingqier=星期二@74 " +
        "xingqiliu=星期六@74 xingqisan=星期三@74 xingqisi=星期四@74 xingqitian=星期天@74 xingqiwu=星期五@74 xingqiyi=星期一@74 " +
        "yumaoqiu=羽毛球@74 baoyu=暴雨@73 changjiao=长焦@73 fangchen=防尘@73 fangshui=防水@73 guangjiao=广角@73 " +
        "hongmi=红米@73 huawei=华为@73 kangshuai=抗摔@73 qiwen=气温@73 rongliang=容量@73 sanre=散热@73 sanxing=三星@73 " +
        "secai=色彩@73 shidu=湿度@73 taifeng=台风@73 weiju=微距@73 xiaomi=小米@73 yijia=一加@73 yinxiang=音箱@73 " +
        "zhijia=支架@73 baohuke=保护壳@73 chuliuqi=处理器@73 taishiji=台式机@73 yitiji=一体机@73 zidiegan=自拍杆@73 " +
        "caozuoxitong=操作系统@73 kuaisuchongdian=快速充电@73 mianburenshi=面部识别@73 wuxianchongdian=无线充电@73 " +
        "yingyongshangdian=应用商店@73 yuyinzhushou=语音助手@73",
        "bangding=绑定@72 bizhi=壁纸@72 daikuan=贷款@72 dianmian=店面@72 edu=额度@72 fenping=分屏@72 guitai=柜台@72 " +
        "houtai=后台@72 huankuan=还款@72 huojia=货架@72 jiebang=解绑@72 jietu=截图@72 kaiguan=开关@72 lingsheng=铃声@72 " +
        "lixi=利息@72 luping=录屏@72 qingtai=前台@72 renzheng=认证@72 shuangpin=双拼@72 suofang=缩放@72 wubi=五笔@72 " +
        "xiala=下拉@72 xiaochuang=小窗@72 xinyong=信用@72 zhengxin=征信@72 zhuti=主题@72 baiyixia=摆一下@72 " +
        "bangyixia=帮一下@72 bangyixia=绑一下@72 banyixia=搬一下@72 baoyixia=包一下@72 baoyixia=抱一下@72 beiyixia=背一下@72 " +
        "cayixia=擦一下@72 changyixia=唱一下@72 chenyixia=沉一下@72 chiyixia=吃一下@72 chuanyixia=穿一下@72 chuiyixia=锤一下@72 " +
        "chuyixia=出一下@72 cuoyixia=搓一下@72 daiyixia=戴一下@72 dayixia=打一下@72 dayixia=答一下@72 dieyixia=叠一下@72 " +
        "dingyixia=钉一下@72 dongyixia=动一下@72 duanyixia=端一下@72 duyixia=读一下@72 fangyixia=放一下@72 fanxinji=翻新机@72 " +
        "fanyixia=翻一下@72 fuyixia=浮一下@72 geiyixia=给一下@72 guayixia=刮一下@72 guayixia=挂一下@72 gunyixia=滚一下@72 " +
        "hanyixia=喊一下@72 heyixia=喝一下@72 houyixia=后一下@72 huangyixia=晃一下@72 huayixia=滑一下@72 huayixia=画一下@72 " +
        "jiangyixia=降一下@72 jianyixia=剪一下@72 jiaoyixia=叫一下@72 jiaoyixia=教一下@72 jiejika=借记卡@72 jieyixia=接一下@72 " +
        "jieyixia=解一下@72 jinyixia=进一下@72 juanyixia=卷一下@72 juyixia=举一下@72 kaiyixia=开一下@72 kangyixia=扛一下@72 " +
        "kanyixia=砍一下@72 kunyixia=捆一下@72 kuyixia=哭一下@72 laiyixia=来一下@72 layixia=拉一下@72 liyixia=里一下@72 " +
        "luoyixia=落一下@72 maiyixia=买一下@72 maiyixia=卖一下@72 mayixia=抹一下@72 nayixia=拿一下@72 nieyixia=捏一下@72 " +
        "paoyixia=抛一下@72 paoyixia=跑一下@72 payixia=爬一下@72 pengyixia=捧一下@72 pengyixia=碰一下@72 piaoyixia=漂一下@72 " +
        "piyixia=劈一下@72 qianyixia=前一下@72 qiaoyixia=敲一下@72 qingyixia=请一下@72 qiyixia=起一下@72 quyixia=去一下@72 " +
        "rangyixia=让一下@72 rengyixia=扔一下@72 rouyixia=揉一下@72 shangyixia=上一下@72 shengyixia=升一下@72 " +
        "shouxufei=手续费@72 shuayixia=刷一下@72 shuiyixia=睡一下@72 shuoyixia=说一下@72 siyixia=撕一下@72 songyixia=送一下@72 " +
        "suoyixia=锁一下@72 taiyixia=抬一下@72 tangyixia=躺一下@72 tayixia=踏一下@72 tiaoyixia=挑一下@72 tiaoyixia=跳一下@72 " +
        "tieyixia=贴一下@72 tingyixia=听一下@72 tiyixia=提一下@72 tiyixia=踢一下@72 tongzhilan=通知栏@72 tuiyixia=推一下@72 " +
        "tuoyixia=托一下@72 tuoyixia=脱一下@72 waiyixia=外一下@72 wanyixia=玩一下@72 wenyixia=问一下@72 woyixia=握一下@72 " +
        "xiangyixia=想一下@72 xiaoyixia=笑一下@72 xiayixia=下一下@72 xieyixia=写一下@72 xingyixia=醒一下@72 xiyixia=洗一下@72 " +
        "xiyixia=系一下@72 xuanfuchuang=悬浮窗@72 xuanyixia=旋一下@72 xueyixia=削一下@72 xueyixia=学一下@72 yaoyixia=摇一下@72 " +
        "yiyixia=移一下@72 youyixia=右一下@72 yueyixia=跃一下@72 zayixia=砸一下@72 zhaiyixia=摘一下@72 zhanshiji=展示机@72 " +
        "zhanyixia=站一下@72 zhaoyixia=找一下@72 zhenyixia=振一下@72 zheyixia=折一下@72 zhuangtailan=状态栏@72 " +
        "zhuangyixia=撞一下@72 zhuanyixia=转一下@72 zhuayixia=抓一下@72 zouyixia=走一下@72 zuanyixia=钻一下@72 " +
        "zuoyixia=做一下@72 zuoyixia=坐一下@72 zuoyixia=左一下@72 ershoushouji=二手手机@72 shimingrenzheng=实名认证@72 " +
        "dijia=低价@71 fanxian=返现@71 gaojia=高价@71 genghuan=更换@71 jianxiu=检修@71 kanjia=砍价@71 libao=礼包@71 " +
        "lihe=礼盒@71 sanbao=三包@71 xiaofei=消费@71 zhihuan=置换@71 zhongjiang=中奖@71 chengbenjia=成本价@71 " +
        "daijinjuan=代金券@71 feiyuanzhuang=非原装@71 lingshoujia=零售价@71 neibujia=内部价@71 pifajia=批发价@71 " +
        "renggongfei=人工费@71 weixiudian=维修店@71 weixiufei=维修费@71 xiaofeijuan=消费券@71 youhuijuan=优惠券@71 " +
        "zuidijia=最低价@71 zuigaojia=最高价@71 fuwuzhongxin=服务中心@71 shouhoufuwu=售后服务@71 yiwaisunhuai=意外损坏@71 " +
        "zhengfubutie=政府补贴@71 baile=摆了@70 bangle=帮了@70 bangle=绑了@70 banle=搬了@70 baole=包了@70 baole=抱了@70 " +
        "baozhuang=包装@70 beile=背了@70 cale=擦了@70 changle=唱了@70 chenle=沉了@70 chuanle=穿了@70 chuile=锤了@70 " +
        "chule=出了@70 cuole=搓了@70 daile=戴了@70 dale=打了@70 dale=答了@70 dengle=等了@70 diele=叠了@70 dier=第二@70 " +
        "dinggou=订购@70 dingle=钉了@70 disan=第三@70 diyi=第一@70 dongle=动了@70 duanle=端了@70 duibi=对比@70 dule=读了@70 " +
        "fangle=放了@70 fanle=翻了@70 feiyong=费用@70 fule=浮了@70 geile=给了@70 guale=刮了@70 guale=挂了@70 gunle=滚了@70 " +
        "hanle=喊了@70 heji=合计@70 hele=喝了@70 hezi=盒子@70 houle=后了@70 huale=滑了@70 huale=画了@70 huangle=晃了@70 " +
        "jiangle=降了@70 jianle=剪了@70 jiaole=叫了@70 jiaole=教了@70 jiele=接了@70 jiele=解了@70 jinle=进了@70 " +
        "jixiao=绩效@70 juanle=卷了@70 jule=举了@70 kaile=开了@70 kangle=扛了@70 kanle=看了@70 kanle=砍了@70 kaohe=考核@70 " +
        "kaolv=考虑@70 kule=哭了@70 kunle=捆了@70 lale=拉了@70 lile=里了@70 luole=落了@70 maile=买了@70 maile=卖了@70 " +
        "male=抹了@70 maoli=毛利@70 nale=拿了@70 niele=捏了@70 paiming=排名@70 paixu=排序@70 pale=爬了@70 paole=抛了@70 " +
        "paole=跑了@70 pengle=捧了@70 pengle=碰了@70 piaole=漂了@70 pile=劈了@70 pingjun=平均@70 qianle=前了@70 " +
        "qiaole=敲了@70 qile=起了@70 qingle=请了@70 qule=去了@70 rangle=让了@70 rengle=扔了@70 roule=揉了@70 shangle=上了@70 " +
        "shangmen=上门@70 shengle=升了@70 shuale=刷了@70 shuihao=税号@70 shuile=睡了@70 shuliang=数量@70 shunfeng=顺丰@70 " +
        "shuole=说了@70 sile=撕了@70 songhuo=送货@70 songle=送了@70 suole=锁了@70 taile=抬了@70 taitou=抬头@70 tale=踏了@70 " +
        "tangle=躺了@70 tiaole=挑了@70 tiaole=跳了@70 tiele=贴了@70 tile=提了@70 tile=踢了@70 tingle=听了@70 tiyan=体验@70 " +
        "tuiding=退订@70 tuile=推了@70 tuole=托了@70 tuole=脱了@70 waile=外了@70 wanle=玩了@70 weibo=微博@70 wenle=问了@70 " +
        "wole=握了@70 xiadan=下单@70 xiale=下了@70 xiangle=想了@70 xiaoji=小计@70 xiaole=笑了@70 xiele=写了@70 xile=洗了@70 " +
        "xile=系了@70 xingle=醒了@70 xuanle=旋了@70 xuele=削了@70 xuele=学了@70 yaole=摇了@70 yile=移了@70 youji=邮寄@70 " +
        "youle=右了@70 yuele=跃了@70 zale=砸了@70 zhaile=摘了@70 zhanle=站了@70 zhaole=找了@70 zhele=折了@70 zhenle=振了@70 " +
        "zhihu=知乎@70 zhuale=抓了@70 zhuangle=撞了@70 zhuanle=转了@70 zongji=总计@70 zoule=走了@70 zuanle=钻了@70 " +
        "zudian=租金@70 zuole=做了@70 zuole=坐了@70 zuole=左了@70 cailiaofei=材料费@70 jiancefei=检测费@70 jinglirun=净利润@70 " +
        "manmankan=慢慢看@70 shuidianfei=水电费@70 shuomingshu=说明书@70 suibiankan=随便看@70 xiaohongshu=小红书@70 " +
        "xiaoshouliang=销售量@70 yingyee=营业额@70 dianzifapiao=电子发票@70 zhizhifapiao=纸质发票@70 bingqie=并且@69 " +
        "biran=必然@69 biru=比如@69 buguan=不管@69 buran=不然@69 caineng=才能@69 chadian=差点@69 chule=除了@69 dagai=大概@69 " +
        "dangran=当然@69 danjia=单价@69 duiyu=对于@69 faner=反而@69 fanzhi=反之@69 genju=根据@69 guanyu=关于@69 " +
        "guoran=果然@69 huanbi=环比@69 jihu=几乎@69 jiran=既然@69 jishi=即使@69 juran=居然@69 lingwai=另外@69 liru=例如@69 " +
        "raner=然而@69 tongbi=同比@69 tongguo=通过@69 wanquan=完全@69 wulun=无论@69 xiajiang=下降@69 yaome=要么@69 " +
        "youqi=尤其@69 zengzhang=增长@69 zhiyao=只要@69 zhiyou=只有@69 zongjia=总价@69 zongshu=总数@69 zongzhi=总之@69 " +
        "baifenbi=百分比@69 kenengxing=可能性@69 jibujide=记不记得@69 zhibuzhidao=知不知道@69 biaoyang=表扬@68 buchang=补偿@68 " +
        "chufa=处罚@68 ciyao=次要@68 fandui=反对@68 fengxian=风险@68 fenxi=分析@68 ganjue=感觉@68 gezhong=各种@68 " +
        "goutong=沟通@68 guanjian=关键@68 hexin=核心@68 huixiang=回想@68 jiangli=奖励@68 jiaofu=交付@68 jiaoliu=交流@68 " +
        "jide=记得@68 jieshou=接受@68 jujue=拒绝@68 kanjian=看见@68 luoshi=落实@68 mouge=某个@68 pandan=判断@68 " +
        "peichang=赔偿@68 peihe=配合@68 pinggu=评估@68 piping=批评@68 qianyue=签约@68 qita=其他@68 quanli=权利@68 " +
        "renhe=任何@68 renshi=认识@68 shenhe=审核@68 shenpi=审批@68 sikao=思考@68 sunshi=损失@68 tanpan=谈判@68 " +
        "tiaokuan=条款@68 tingjian=听见@68 tuijin=推进@68 wangji=忘记@68 xiangqi=想起@68 xieshang=协商@68 xieyi=协议@68 " +
        "xiezuo=协作@68 yanjiu=研究@68 yiwu=义务@68 yuce=预测@68 zeren=责任@68",
        "zhichi=支持@68 zhixing=执行@68 lingyige=另一个@68 anjing=安静@67 changjian=常见@67 changqi=长期@67 " +
        "chuantong=传统@67 diji=低级@67 duanqi=短期@67 fanhua=繁华@67 feishi=费事@67 ganjing=干净@67 gaoji=高级@67 " +
        "hanjian=罕见@67 jianglai=将来@67 jinan=济南@67 lengqing=冷清@67 pianpi=偏僻@67 qingyi=轻易@67 renao=热闹@67 " +
        "shengshi=省事@67 shushi=舒适@67 tuichi=推迟@67 weilai=未来@67 weixian=危险@67 xiandai=现代@67 xinying=新颖@67 " +
        "yanqi=延期@67 yongjiu=永久@67 zhanshi=暂时@67 zhengjie=整洁@67 baihao=摆好@66 banghao=帮好@66 banghao=绑好@66 " +
        "banhao=搬好@66 baoding=保定@66 baohao=包好@66 baohao=抱好@66 beihao=背好@66 cahao=擦好@66 cangzhou=沧州@66 " +
        "changchun=长春@66 changhao=唱好@66 chengde=承德@66 chenhao=沉好@66 chihao=吃好@66 chuanhao=穿好@66 chuhao=出好@66 " +
        "chuihao=锤好@66 cuohao=搓好@66 dahao=打好@66 dahao=答好@66 daihao=戴好@66 denghao=等好@66 diehao=叠好@66 " +
        "dinghao=钉好@66 dongguan=东莞@66 donghao=动好@66 duanhao=端好@66 duhao=读好@66 fanghao=放好@66 fanhao=翻好@66 " +
        "foshan=佛山@66 fuhao=浮好@66 geihao=给好@66 guahao=刮好@66 guahao=挂好@66 gunhao=滚好@66 handan=邯郸@66 " +
        "hanhao=喊好@66 haoba=好吧@66 hehao=喝好@66 hengshui=衡水@66 houhao=后好@66 huahao=滑好@66 huahao=画好@66 " +
        "huanghao=晃好@66 huizhou=惠州@66 jianghao=降好@66 jianhao=剪好@66 jiaohao=叫好@66 jiaohao=教好@66 jiaxing=嘉兴@66 " +
        "jiehao=接好@66 jiehao=解好@66 jinhao=进好@66 jinhua=金华@66 juanhao=卷好@66 juhao=举好@66 kaihao=开好@66 " +
        "kanghao=扛好@66 kanhao=看好@66 kanhao=砍好@66 kuhao=哭好@66 kunhao=捆好@66 lahao=拉好@66 laihao=来好@66 " +
        "langfang=廊坊@66 lanzhou=兰州@66 linyi=临沂@66 luohao=落好@66 luoyang=洛阳@66 mahao=抹好@66 maihao=卖好@66 " +
        "nahao=拿好@66 nanchang=南昌@66 niehao=捏好@66 nikan=你看@66 nilai=你来@66 ningbo=宁波@66 niqu=你去@66 niyao=你要@66 " +
        "pahao=爬好@66 paohao=抛好@66 paohao=跑好@66 penghao=捧好@66 penghao=碰好@66 piaohao=漂好@66 pihao=劈好@66 " +
        "qianhao=前好@66 qiaohao=敲好@66 qihao=起好@66 qinghao=请好@66 quhao=去好@66 ranghao=让好@66 renghao=扔好@66 " +
        "rouhao=揉好@66 shanghao=上好@66 shaoxing=绍兴@66 shenghao=升好@66 shuahao=刷好@66 shuihao=睡好@66 sihao=撕好@66 " +
        "songhao=送好@66 suohao=锁好@66 tahao=踏好@66 taihao=抬好@66 taiyuan=太原@66 tanghao=躺好@66 tangshan=唐山@66 " +
        "tiaohao=挑好@66 tiaohao=跳好@66 tihao=提好@66 tihao=踢好@66 tinghao=听好@66 tuihao=推好@66 tuohao=托好@66 " +
        "tuohao=脱好@66 waihao=外好@66 wanhao=玩好@66 weifang=潍坊@66 wenhao=问好@66 wenzhou=温州@66 wohao=握好@66 " +
        "wokan=我看@66 wolai=我来@66 woqu=我去@66 wuxi=无锡@66 xiahao=下好@66 xianghao=想好@66 xiaohao=笑好@66 xiehao=写好@66 " +
        "xihao=洗好@66 xihao=系好@66 xinghao=醒好@66 xingtai=邢台@66 xining=西宁@66 xuanhao=旋好@66 xuehao=削好@66 " +
        "xuehao=学好@66 yantai=烟台@66 yaohao=摇好@66 yihao=移好@66 yinchuan=银川@66 youhao=右好@66 yuehao=跃好@66 " +
        "zahao=砸好@66 zhaihao=摘好@66 zhanhao=站好@66 zhaohao=找好@66 zhehao=折好@66 zhenhao=振好@66 zhongshan=中山@66 " +
        "zhuahao=抓好@66 zhuanghao=撞好@66 zhuanhao=转好@66 zhuhai=珠海@66 zouhao=走好@66 zuanhao=钻好@66 zuohao=坐好@66 " +
        "zuohao=左好@66 nalimai=哪里卖@66 qinhuangdao=秦皇岛@66 shijiazhuang=石家庄@66 youwenti=有问题@66 " +
        "zhangjiakou=张家口@66 huhehaote=呼和浩特@66 baozhong=保重@65 fangxue=放学@65 geiwo=给我@65 haoxiang=好像@65 " +
        "hongdeng=红灯@65 huangdeng=黄灯@65 huijian=回见@65 jinmen=进门@65 kaiche=开车@65 kending=肯定@65 lvdeng=绿灯@65 " +
        "lvse=绿色@65 nanhai=男孩@65 nvhai=女孩@65 sanbu=散步@65 shangxue=上学@65 zoulu=走路@65 zuoche=坐车@65 " +
        "banmaxian=斑马线@65 dangranle=当然了@65 huitouliao=回头聊@65 kandongle=看懂了@65 keyima=可以吗@65 maidaole=买到了@65 " +
        "meishier=没事儿@65 mingbaile=明白了@65 tingdongle=听懂了@65 xuehuile=学会了@65 zhendema=真的吗@65 mafannile=麻烦你了@65 " +
        "mashangjiulai=马上就来@65 woxianzoule=我先走了@65 ande=暗的@64 baidao=摆到@64 bandao=搬到@64 bangdao=帮到@64 " +
        "bangdao=绑到@64 baodao=包到@64 baodao=抱到@64 baode=薄的@64 beidao=背到@64 cadao=擦到@64 changdao=唱到@64 " +
        "changde=长的@64 chendao=沉到@64 chidao=吃到@64 chuandao=穿到@64 chudao=出到@64 chuidao=锤到@64 cude=粗的@64 " +
        "cuodao=搓到@64 dadao=打到@64 dadao=答到@64 dade=大的@64 daidao=戴到@64 dengdao=等到@64 dide=低的@64 diedao=叠到@64 " +
        "dingdao=钉到@64 dongdao=动到@64 duandao=端到@64 duande=短的@64 dudao=读到@64 duode=多的@64 fandao=翻到@64 " +
        "fangdao=放到@64 fudao=浮到@64 gande=干的@64 gaode=高的@64 geidao=给到@64 guadao=刮到@64 guadao=挂到@64 " +
        "guangjie=逛街@64 gundao=滚到@64 handao=喊到@64 hedao=喝到@64 houdao=后到@64 houde=厚的@64 huadao=滑到@64 " +
        "huadao=画到@64 huaide=坏的@64 huangdao=晃到@64 jiandao=剪到@64 jiangdao=降到@64 jiaodao=叫到@64 jiaodao=教到@64 " +
        "jiedao=接到@64 jiedao=解到@64 jindao=进到@64 jiude=旧的@64 juandao=卷到@64 judao=举到@64 kaidao=开到@64 " +
        "kanbing=看病@64 kandao=砍到@64 kangdao=扛到@64 kuaide=快的@64 kuande=宽的@64 kudao=哭到@64 kundao=捆到@64 " +
        "ladao=拉到@64 laidao=来到@64 laode=老的@64 lengde=冷的@64 liangde=亮的@64 liangde=凉的@64 lidao=里到@64 lifa=理发@64 " +
        "luodao=落到@64 madao=抹到@64 maidao=买到@64 maidao=卖到@64 mande=慢的@64 mangde=忙的@64 nadao=拿到@64 nalier=哪儿@64 " +
        "niedao=捏到@64 nuande=暖的@64 padao=爬到@64 pangde=胖的@64 paodao=抛到@64 paodao=跑到@64 pengdao=捧到@64 " +
        "pengdao=碰到@64 piaodao=漂到@64 pidao=劈到@64 qiandao=前到@64 qiangde=强的@64 qiaodao=敲到@64 qidao=起到@64 " +
        "qingdao=请到@64 qudao=去到@64 rangdao=让到@64 rede=热的@64 rengdao=扔到@64 roudao=揉到@64 ruande=软的@64 " +
        "ruode=弱的@64 saodi=扫地@64 shangdao=上到@64 shaode=少的@64 shengdao=升到@64 shide=湿的@64 shoude=瘦的@64 " +
        "shoushi=收拾@64 shuadao=刷到@64 shuidao=睡到@64 shuodao=说到@64 sidao=撕到@64 songdao=送到@64 suodao=锁到@64 " +
        "tadao=踏到@64 taidao=抬到@64 tangdao=躺到@64 tiaodao=挑到@64 tiaodao=跳到@64 tidao=提到@64 tidao=踢到@64 " +
        "tiedao=贴到@64 tuidao=推到@64 tuodao=托到@64 tuodao=脱到@64 tuodi=拖地@64 waidao=外到@64 wandao=玩到@64 " +
        "wande=晚的@64 wendao=问到@64 wodao=握到@64 xiadao=下到@64 xiande=闲的@64 xiangdao=想到@64 xiaodao=笑到@64 " +
        "xiaode=小的@64 xidao=洗到@64 xidao=系到@64 xide=细的@64 xiedao=写到@64 xinde=新的@64 xingdao=醒到@64 xitou=洗头@64 " +
        "xuandao=旋到@64 xuedao=削到@64 xuedao=学到@64 yaodao=摇到@64 yidao=移到@64 yikuai=一块@64 yingde=硬的@64 " +
        "youdao=右到@64 yuding=预定@64 yuedao=跃到@64 zadao=砸到@64 zaode=早的@64 zhaidao=摘到@64 zhaide=窄的@64 " +
        "zhandao=站到@64 zhaodao=找到@64 zhedao=折到@64 zhendao=振到@64 zhengli=整理@64 zhuadao=抓到@64 zhuandao=转到@64 " +
        "zhuangdao=撞到@64 zoudao=走到@64 zuandao=钻到@64 zuodao=做到@64 zuodao=坐到@64 zuodao=左到@64 xiyifu=洗衣服@64 " +
        "yihuir=一会儿@64 yidianer=一点儿@63 yizhiyilai=一直以来@63 anle=暗了@62 baiwan=摆完@62 bangwan=帮完@62 bangwan=绑完@62 " +
        "banwan=搬完@62 baole=薄了@62 baowan=包完@62 baowan=抱完@62 beiwan=背完@62 budong=不懂@62 cawan=擦完@62 " +
        "changle=长了@62 changwan=唱完@62 chenwan=沉完@62 chiwan=吃完@62 chuanwan=穿完@62 chuiwan=锤完@62 chuwan=出完@62 " +
        "cule=粗了@62 cuowan=搓完@62 daiwan=戴完@62 dale=大了@62 dawan=打完@62 dawan=答完@62 dengwan=等完@62 diewan=叠完@62 " +
        "dile=低了@62 dingwan=钉完@62 dongle=懂了@62 dongwan=动完@62 duanle=短了@62 duanwan=端完@62 duole=多了@62 " +
        "duwan=读完@62 fangwan=放完@62 fanwan=翻完@62 fuwan=浮完@62 ganle=干了@62 gaole=高了@62 geiwan=给完@62 guawan=刮完@62 " +
        "guawan=挂完@62",
        "gunwan=滚完@62 hanwan=喊完@62 haole=好了@62 hewan=喝完@62 houle=厚了@62 houwan=后完@62 huaile=坏了@62 " +
        "huangwan=晃完@62 huawan=滑完@62 huawan=画完@62 jiangwan=降完@62 jianwan=剪完@62 jiaowan=叫完@62 jiaowan=教完@62 " +
        "jiewan=接完@62 jiewan=解完@62 jinwan=进完@62 jiule=旧了@62 juanwan=卷完@62 juwan=举完@62 kaiwan=开完@62 " +
        "kangwan=扛完@62 kanwan=看完@62 kanwan=砍完@62 kuaile=快了@62 kuanle=宽了@62 kunwan=捆完@62 kuwan=哭完@62 " +
        "laiwan=来完@62 laole=老了@62 lawan=拉完@62 liangle=亮了@62 liangle=凉了@62 liwan=里完@62 luowan=落完@62 " +
        "maiwan=买完@62 maiwan=卖完@62 mangle=忙了@62 manle=慢了@62 mawan=抹完@62 mingbai=明白@62 nawan=拿完@62 " +
        "niewan=捏完@62 nuanle=暖了@62 pangle=胖了@62 paowan=抛完@62 paowan=跑完@62 pawan=爬完@62 pengwan=捧完@62 " +
        "pengwan=碰完@62 piaowan=漂完@62 piwan=劈完@62 qiangle=强了@62 qianwan=前完@62 qiaowan=敲完@62 qingchu=清楚@62 " +
        "qingwan=请完@62 qiwan=起完@62 quwan=去完@62 rangwan=让完@62 rengwan=扔完@62 rouwan=揉完@62 ruanle=软了@62 " +
        "ruole=弱了@62 shangwan=上完@62 shaole=少了@62 shengwan=升完@62 shile=湿了@62 shoule=瘦了@62 shuawan=刷完@62 " +
        "shuiwan=睡完@62 shuowan=说完@62 siwan=撕完@62 songwan=送完@62 suowan=锁完@62 taiwan=抬完@62 tangwan=躺完@62 " +
        "tawan=踏完@62 tiaowan=挑完@62 tiaowan=跳完@62 tiewan=贴完@62 tingwan=听完@62 tiwan=提完@62 tiwan=踢完@62 " +
        "tuiwan=推完@62 tuowan=托完@62 tuowan=脱完@62 waiwan=外完@62 wanle=晚了@62 wanwan=玩完@62 wenwan=问完@62 " +
        "wowan=握完@62 xiangwan=想完@62 xianle=闲了@62 xiaole=小了@62 xiaowan=笑完@62 xiawan=下完@62 xiewan=写完@62 " +
        "xile=细了@62 xingwan=醒完@62 xinle=新了@62 xiwan=洗完@62 xiwan=系完@62 xuanwan=旋完@62 xuewan=削完@62 xuewan=学完@62 " +
        "yaowan=摇完@62 yingle=硬了@62 yiwan=移完@62 youwan=右完@62 yuewan=跃完@62 zaole=早了@62 zawan=砸完@62 zhaile=窄了@62 " +
        "zhaiwan=摘完@62 zhanwan=站完@62 zhaowan=找完@62 zhenwan=振完@62 zhewan=折完@62 zhuangwan=撞完@62 zhuanwan=转完@62 " +
        "zhuawan=抓完@62 zouwan=走完@62 zuanwan=钻完@62 zuowan=做完@62 zuowan=坐完@62 zuowan=左完@62 baihuilai=摆回来@62 " +
        "banghuilai=帮回来@62 banghuilai=绑回来@62 banhuilai=搬回来@62 baohuilai=包回来@62 baohuilai=抱回来@62 " +
        "beihuilai=背回来@62 buqingchu=不清楚@62 buqueding=不确定@62 butongyi=不同意@62 cahuilai=擦回来@62 " +
        "changhuilai=唱回来@62 chenhuilai=沉回来@62 chihuilai=吃回来@62 chuanhuilai=穿回来@62 chuhuilai=出回来@62 " +
        "chuihuilai=锤回来@62 cuohuilai=搓回来@62 dahuilai=打回来@62 dahuilai=答回来@62 daihuilai=戴回来@62 " +
        "denghuilai=等回来@62 diehuilai=叠回来@62 dinghuilai=钉回来@62 donghuilai=动回来@62 duanhuilai=端回来@62 " +
        "duhuilai=读回来@62 fanghuilai=放回来@62 fanhuilai=翻回来@62 fuhuilai=浮回来@62 geihuilai=给回来@62 guahuilai=刮回来@62 " +
        "guahuilai=挂回来@62 gunhuilai=滚回来@62 hanhuilai=喊回来@62 hehuilai=喝回来@62 houhuilai=后回来@62 huahuilai=滑回来@62 " +
        "huahuilai=画回来@62 huanghuilai=晃回来@62 jianghuilai=降回来@62 jianhuilai=剪回来@62 jiaohuilai=叫回来@62 " +
        "jiaohuilai=教回来@62 jiehuilai=接回来@62 jiehuilai=解回来@62 jinhuilai=进回来@62 juanhuilai=卷回来@62 " +
        "juhuilai=举回来@62 kaihuilai=开回来@62 kanghuilai=扛回来@62 kanhuilai=看回来@62 kanhuilai=砍回来@62 kuhuilai=哭回来@62 " +
        "kunhuilai=捆回来@62 lahuilai=拉回来@62 laihuilai=来回来@62 lihuilai=里回来@62 luohuilai=落回来@62 mahuilai=抹回来@62 " +
        "maihuilai=买回来@62 maihuilai=卖回来@62 nahuilai=拿回来@62 niehuilai=捏回来@62 pahuilai=爬回来@62 paohuilai=抛回来@62 " +
        "paohuilai=跑回来@62 penghuilai=捧回来@62 penghuilai=碰回来@62 piaohuilai=漂回来@62 pihuilai=劈回来@62 " +
        "qianhuilai=前回来@62 qiaohuilai=敲回来@62 qihuilai=起回来@62 qinghuilai=请回来@62 quhuilai=去回来@62 " +
        "ranghuilai=让回来@62 renghuilai=扔回来@62 rouhuilai=揉回来@62 shanghuilai=上回来@62 shenghuilai=升回来@62 " +
        "shuahuilai=刷回来@62 shuihuilai=睡回来@62 shuohuilai=说回来@62 sihuilai=撕回来@62 songhuilai=送回来@62 " +
        "suohuilai=锁回来@62 tahuilai=踏回来@62 taihuilai=抬回来@62 tanghuilai=躺回来@62 tiaohuilai=挑回来@62 " +
        "tiaohuilai=跳回来@62 tiehuilai=贴回来@62 tihuilai=提回来@62 tihuilai=踢回来@62 tinghuilai=听回来@62 " +
        "tuihuilai=推回来@62 tuohuilai=托回来@62 tuohuilai=脱回来@62 waihuilai=外回来@62 wanhuilai=玩回来@62 " +
        "wenhuilai=问回来@62 wohuilai=握回来@62 xiahuilai=下回来@62 xianghuilai=想回来@62 xiaohuilai=笑回来@62 " +
        "xiehuilai=写回来@62 xihuilai=洗回来@62 xihuilai=系回来@62 xinghuilai=醒回来@62 xuanhuilai=旋回来@62 " +
        "xuehuilai=削回来@62 xuehuilai=学回来@62 yaohuilai=摇回来@62 yihuilai=移回来@62 youhuilai=右回来@62 yuehuilai=跃回来@62 " +
        "zahuilai=砸回来@62 zhaihuilai=摘回来@62 zhanhuilai=站回来@62 zhaohuilai=找回来@62 zhehuilai=折回来@62 " +
        "zhenhuilai=振回来@62 zhuahuilai=抓回来@62 zhuanghuilai=撞回来@62 zhuanhuilai=转回来@62 zouhuilai=走回来@62 " +
        "zuanhuilai=钻回来@62 zuohuilai=做回来@62 zuohuilai=坐回来@62 zuohuilai=左回来@62 yiwu=义乌@61 buxihuan=不喜欢@61 " +
        "buyuanyi=不愿意@61 daoshang=刀上@60 guoshang=锅上@60 wanshang=碗上@60 anyidian=暗一点@60 baichulai=摆出来@60 " +
        "baiguolai=摆过来@60 baiqilai=摆起来@60 banchulai=搬出来@60 bangchulai=帮出来@60 bangchulai=绑出来@60 " +
        "bangguolai=帮过来@60 bangguolai=绑过来@60 bangqilai=帮起来@60 bangqilai=绑起来@60 banguolai=搬过来@60 " +
        "banqilai=搬起来@60 baobaoshang=包包上@60 baochulai=包出来@60 baochulai=抱出来@60 baoguolai=包过来@60 " +
        "baoguolai=抱过来@60 baoqilai=包起来@60 baoqilai=抱起来@60 baoyidian=薄一点@60 beichulai=背出来@60 beiguolai=背过来@60 " +
        "beiqilai=背起来@60 beizishang=被子上@60 bingxiangshang=冰箱上@60 cachulai=擦出来@60 caguolai=擦过来@60 " +
        "caqilai=擦起来@60 changchulai=唱出来@60 changguolai=唱过来@60 changqilai=唱起来@60 changyidian=长一点@60 " +
        "chenchulai=沉出来@60 chenguolai=沉过来@60 chenqilai=沉起来@60 chichulai=吃出来@60 chiguolai=吃过来@60 " +
        "chiqilai=吃起来@60 chuanchulai=穿出来@60 chuangdanshang=床单上@60 chuanguolai=穿过来@60 chuanqilai=穿起来@60 " +
        "chuchulai=出出来@60 chuguolai=出过来@60 chuichulai=锤出来@60 chuiguolai=锤过来@60 chuiqilai=锤起来@60 " +
        "chuqilai=出起来@60 cuochulai=搓出来@60 cuoguolai=搓过来@60 cuoqilai=搓起来@60 cuyidian=粗一点@60 dachulai=打出来@60 " +
        "dachulai=答出来@60 daguolai=打过来@60 daguolai=答过来@60 daichulai=戴出来@60 daiguolai=戴过来@60 daiqilai=戴起来@60 " +
        "daqilai=打起来@60 daqilai=答起来@60 dayidian=大一点@60 dengchulai=等出来@60 dengguolai=等过来@60 dengqilai=等起来@60 " +
        "dianchishang=电池上@60 diannaoshang=电脑上@60 dianshishang=电视上@60 diechulai=叠出来@60 dieguolai=叠过来@60 " +
        "dieqilai=叠起来@60 dingchulai=钉出来@60 dingguolai=钉过来@60 dingqilai=钉起来@60 diyidian=低一点@60 " +
        "dongchulai=动出来@60 dongguolai=动过来@60 dongqilai=动起来@60 duanchulai=端出来@60 duanguolai=端过来@60 " +
        "duanqilai=端起来@60 duanyidian=短一点@60 duchulai=读出来@60 duguolai=读过来@60 duoyidian=多一点@60 duqilai=读起来@60 " +
        "erjishang=耳机上@60 fanchulai=翻出来@60 fangchulai=放出来@60 fangguolai=放过来@60 fangqilai=放起来@60 " +
        "fanguolai=翻过来@60 fanheshang=饭盒上@60 fanqilai=翻起来@60 fuchulai=浮出来@60 fuguolai=浮过来@60 fuqilai=浮起来@60 " +
        "ganyidian=干一点@60 gaoyidian=高一点@60 geichulai=给出来@60 geiguolai=给过来@60 geiqilai=给起来@60 guachulai=刮出来@60 " +
        "guachulai=挂出来@60 guaguolai=刮过来@60 guaguolai=挂过来@60 guaqilai=刮起来@60 guaqilai=挂起来@60 gunchulai=滚出来@60 " +
        "gunguolai=滚过来@60 gunqilai=滚起来@60 hanchulai=喊出来@60 hanguolai=喊过来@60 hanqilai=喊起来@60 haoyidian=好一点@60 " +
        "hechulai=喝出来@60 heguolai=喝过来@60 heqilai=喝起来@60 houchulai=后出来@60 houguolai=后过来@60 houqilai=后起来@60 " +
        "houyidian=厚一点@60 huachulai=滑出来@60 huachulai=画出来@60 huaguolai=滑过来@60 huaguolai=画过来@60 " +
        "huaiyidian=坏一点@60 huangchulai=晃出来@60 huangguolai=晃过来@60 huangqilai=晃起来@60 huaqilai=滑起来@60 " +
        "huaqilai=画起来@60 jianchulai=剪出来@60 jiandaoshang=剪刀上@60 jiangchulai=降出来@60 jiangguolai=降过来@60 " +
        "jiangqilai=降起来@60 jianguolai=剪过来@60 jianpanshang=键盘上@60 jianqilai=剪起来@60 jiaochulai=叫出来@60 " +
        "jiaochulai=教出来@60 jiaoguolai=叫过来@60 jiaoguolai=教过来@60 jiaoqilai=叫起来@60 jiaoqilai=教起来@60 " +
        "jiechulai=接出来@60 jiechulai=解出来@60 jieguolai=接过来@60 jieguolai=解过来@60 jieqilai=接起来@60 jieqilai=解起来@60 " +
        "jinchulai=进出来@60 jinguolai=进过来@60 jingzishang=镜子上@60 jinqilai=进起来@60 jiuyidian=旧一点@60 " +
        "juanchulai=卷出来@60 juanguolai=卷过来@60 juanqilai=卷起来@60 juchulai=举出来@60 juguolai=举过来@60 juqilai=举起来@60 " +
        "kaichulai=开出来@60 kaiguolai=开过来@60 kaiqilai=开起来@60 kanchulai=看出来@60 kanchulai=砍出来@60 " +
        "kangchulai=扛出来@60 kangguolai=扛过来@60 kangqilai=扛起来@60 kanguolai=看过来@60 kanguolai=砍过来@60 " +
        "kanqilai=看起来@60 kanqilai=砍起来@60 kongdiaoshang=空调上@60 kuaiyidian=快一点@60 kuaizishang=筷子上@60 " +
        "kuanyidian=宽一点@60 kuchulai=哭出来@60 kuguolai=哭过来@60 kunchulai=捆出来@60 kunguolai=捆过来@60 kunqilai=捆起来@60 " +
        "kuqilai=哭起来@60",
        "kuzishang=裤子上@60 lachulai=拉出来@60 laguolai=拉过来@60 laichulai=来出来@60 laiguolai=来过来@60 laiqilai=来起来@60 " +
        "laoyidian=老一点@60 laqilai=拉起来@60 lengyidian=冷一点@60 liangyidian=亮一点@60 liangyidian=凉一点@60 " +
        "lichulai=里出来@60 liguolai=里过来@60 liqilai=里起来@60 luochulai=落出来@60 luoguolai=落过来@60 luoqilai=落起来@60 " +
        "machulai=抹出来@60 maguolai=抹过来@60 maichulai=买出来@60 maichulai=卖出来@60 maiguolai=买过来@60 maiguolai=卖过来@60 " +
        "maiqilai=买起来@60 maiqilai=卖起来@60 mangyidian=忙一点@60 manyidian=慢一点@60 maojinshang=毛巾上@60 " +
        "maozishang=帽子上@60 maqilai=抹起来@60 nachulai=拿出来@60 naguolai=拿过来@60 naqilai=拿起来@60 niechulai=捏出来@60 " +
        "nieguolai=捏过来@60 nieqilai=捏起来@60 nuanyidian=暖一点@60 pachulai=爬出来@60 paguolai=爬过来@60 pangyidian=胖一点@60 " +
        "panzishang=盘子上@60 paochulai=抛出来@60 paochulai=跑出来@60 paoguolai=抛过来@60 paoguolai=跑过来@60 " +
        "paoqilai=抛起来@60 paoqilai=跑起来@60 paqilai=爬起来@60 pengchulai=捧出来@60 pengchulai=碰出来@60 pengguolai=捧过来@60 " +
        "pengguolai=碰过来@60 pengqilai=捧起来@60 pengqilai=碰起来@60 piaochulai=漂出来@60 piaoguolai=漂过来@60 " +
        "piaoqilai=漂起来@60 pichulai=劈出来@60 piguolai=劈过来@60 pingbanshang=平板上@60 pingmushang=屏幕上@60 " +
        "piqilai=劈起来@60 qianbaoshang=钱包上@60 qianchulai=前出来@60 qianguolai=前过来@60 qiangyidian=强一点@60 " +
        "qianqilai=前起来@60 qiaochulai=敲出来@60 qiaoguolai=敲过来@60 qiaoqilai=敲起来@60 qichulai=起出来@60 " +
        "qiguolai=起过来@60 qingchulai=请出来@60 qingguolai=请过来@60 qingqilai=请起来@60 qiqilai=起起来@60 quchulai=去出来@60 " +
        "quguolai=去过来@60 quqilai=去起来@60 rangchulai=让出来@60 rangguolai=让过来@60 rangqilai=让起来@60 " +
        "rengchulai=扔出来@60 rengguolai=扔过来@60 rengqilai=扔起来@60 reyidian=热一点@60 rouchulai=揉出来@60 " +
        "rouguolai=揉过来@60 rouqilai=揉起来@60 ruanyidian=软一点@60 ruoyidian=弱一点@60 shangchulai=上出来@60 " +
        "shangguolai=上过来@60 shangqilai=上起来@60 shaoyidian=少一点@60 shaozishang=勺子上@60 shengchulai=升出来@60 " +
        "shengguolai=升过来@60 shengqilai=升起来@60 shiyidian=湿一点@60 shoubiaoshang=手表上@60 shouhuanshang=手环上@60 " +
        "shoujishang=手机上@60 shoutaoshang=手套上@60 shouyidian=瘦一点@60 shuachulai=刷出来@60 shuaguolai=刷过来@60 " +
        "shuaqilai=刷起来@60 shubiaoshang=鼠标上@60 shuibeishang=水杯上@60 shuichulai=睡出来@60 shuiguolai=睡过来@60 " +
        "shuiqilai=睡起来@60 shuochulai=说出来@60 shuoguolai=说过来@60 shuoqilai=说起来@60 shuzishang=梳子上@60 " +
        "sichulai=撕出来@60 siguolai=撕过来@60 siqilai=撕起来@60 songchulai=送出来@60 songguolai=送过来@60 songqilai=送起来@60 " +
        "suochulai=锁出来@60 suoguolai=锁过来@60 suoqilai=锁起来@60 tachulai=踏出来@60 taguolai=踏过来@60 taichulai=抬出来@60 " +
        "taiguolai=抬过来@60 taiqilai=抬起来@60 tangchulai=躺出来@60 tangguolai=躺过来@60 tangqilai=躺起来@60 taqilai=踏起来@60 " +
        "tiaochulai=挑出来@60 tiaochulai=跳出来@60 tiaoguolai=挑过来@60 tiaoguolai=跳过来@60 tiaoqilai=挑起来@60 " +
        "tiaoqilai=跳起来@60 tichulai=提出来@60 tichulai=踢出来@60 tiechulai=贴出来@60 tieguolai=贴过来@60 tiemoshang=贴膜上@60 " +
        "tieqilai=贴起来@60 tiguolai=提过来@60 tiguolai=踢过来@60 tingchulai=听出来@60 tingguolai=听过来@60 tingqilai=听起来@60 " +
        "tiqilai=提起来@60 tiqilai=踢起来@60 tuichulai=推出来@60 tuiguolai=推过来@60 tuiqilai=推起来@60 tuochulai=托出来@60 " +
        "tuochulai=脱出来@60 tuoguolai=托过来@60 tuoguolai=脱过来@60 tuoqilai=托起来@60 tuoqilai=脱起来@60 waichulai=外出来@60 " +
        "waiguolai=外过来@60 waiqilai=外起来@60 wanchulai=玩出来@60 wanguolai=玩过来@60 wanqilai=玩起来@60 wanyidian=晚一点@60 " +
        "wazishang=袜子上@60 weijinshang=围巾上@60 wenchulai=问出来@60 wenguolai=问过来@60 wenqilai=问起来@60 " +
        "wochulai=握出来@60 woguolai=握过来@60 woqilai=握起来@60 xiachulai=下出来@60 xiaguolai=下过来@60 xiangchulai=想出来@60 " +
        "xiangguolai=想过来@60 xiangjishang=相机上@60 xiangqilai=想起来@60 xianyidian=闲一点@60 xiaochulai=笑出来@60 " +
        "xiaoguolai=笑过来@60 xiaoqilai=笑起来@60 xiaoyidian=小一点@60 xiaqilai=下起来@60 xichulai=洗出来@60 xichulai=系出来@60 " +
        "xiechulai=写出来@60 xieguolai=写过来@60 xieqilai=写起来@60 xiezishang=鞋子上@60 xiguolai=洗过来@60 xiguolai=系过来@60 " +
        "xingchulai=醒出来@60 xingguolai=醒过来@60 xingqilai=醒起来@60 xinyidian=新一点@60 xiqilai=洗起来@60 xiqilai=系起来@60 " +
        "xiyidian=细一点@60 xuanchulai=旋出来@60 xuanguolai=旋过来@60 xuanqilai=旋起来@60 xuechulai=削出来@60 " +
        "xuechulai=学出来@60 xueguolai=削过来@60 xueguolai=学过来@60 xueqilai=削起来@60 xueqilai=学起来@60 " +
        "yanjingshang=眼镜上@60 yaochulai=摇出来@60 yaoguolai=摇过来@60 yaoqilai=摇起来@60 yashuashang=牙刷上@60 " +
        "yichulai=移出来@60 yifushang=衣服上@60 yiguolai=移过来@60 yingyidian=硬一点@60 yinxiangshang=音箱上@60 " +
        "yiqilai=移起来@60 youchulai=右出来@60 youguolai=右过来@60 youqilai=右起来@60 yuechulai=跃出来@60 yueguolai=跃过来@60 " +
        "yueqilai=跃起来@60 yusanshang=雨伞上@60 zachulai=砸出来@60 zaguolai=砸过来@60 zaoyidian=早一点@60 zaqilai=砸起来@60 " +
        "zhaichulai=摘出来@60 zhaiguolai=摘过来@60 zhaiqilai=摘起来@60 zhaiyidian=窄一点@60 zhanchulai=站出来@60 " +
        "zhanguolai=站过来@60 zhanqilai=站起来@60 zhaochulai=找出来@60 zhaoguolai=找过来@60 zhaoqilai=找起来@60 " +
        "zhechulai=折出来@60 zheguolai=折过来@60 zhenchulai=振出来@60 zhenguolai=振过来@60 zhenqilai=振起来@60 " +
        "zheqilai=折起来@60 zhijiashang=支架上@60 zhuachulai=抓出来@60 zhuaguolai=抓过来@60 zhuanchulai=转出来@60 " +
        "zhuangchulai=撞出来@60 zhuangguolai=撞过来@60 zhuangqilai=撞起来@60 zhuanguolai=转过来@60 zhuanqilai=转起来@60 " +
        "zhuaqilai=抓起来@60 zouchulai=走出来@60 zouguolai=走过来@60 zouqilai=走起来@60 zuanchulai=钻出来@60 " +
        "zuanguolai=钻过来@60 zuanqilai=钻起来@60 zuochulai=做出来@60 zuochulai=坐出来@60 zuochulai=左出来@60 " +
        "zuoguolai=做过来@60 zuoguolai=坐过来@60 zuoguolai=左过来@60 zuoqilai=做起来@60 zuoqilai=坐起来@60 zuoqilai=左起来@60 " +
        "baohukeshang=保护壳上@60 bijibenshang=笔记本上@60 chongdianqishang=充电器上@60 dayinjishang=打印机上@60 " +
        "dianfanbaoshang=电饭煲上@60 dianfengshanshang=电风扇上@60 ganghuamoshang=钢化膜上@60 jiashiqishang=加湿器上@60 " +
        "jinghuaqishang=净化器上@60 luyouqishang=路由器上@60 reshuiqishang=热水器上@60 saodijishang=扫地机上@60 " +
        "shujuxianshang=数据线上@60 weibolushang=微波炉上@60 xianshiqishang=显示器上@60 xiyijishang=洗衣机上@60 " +
        "zaibianyiyidian=再便宜一点@60 zhuhe=祝贺@59 xiawuhao=下午好@59 zhongwuhao=中午好@59 guoqingkuaile=国庆快乐@59 " +
        "zhongqiukuaile=中秋快乐@59 zhoumoyukuai=周末愉快@59 baiguo=摆过@58 baihui=摆会@58 baijian=摆见@58 baikai=摆开@58 " +
        "bangguo=帮过@58 bangguo=绑过@58 banghui=帮会@58 banghui=绑会@58 bangjian=帮见@58 bangjian=绑见@58 bangkai=帮开@58 " +
        "bangkai=绑开@58 banguo=搬过@58 banhui=搬会@58 banjian=搬见@58 bankai=搬开@58 baoguo=包过@58 baoguo=抱过@58 " +
        "baohui=包会@58 baohui=抱会@58 baojian=包见@58 baojian=抱见@58 baokai=包开@58 baokai=抱开@58 beiguo=背过@58 " +
        "beihui=背会@58 beijian=背见@58 beikai=背开@58 bumang=不忙@58 caguo=擦过@58 cahui=擦会@58 cajian=擦见@58 " +
        "cakai=擦开@58 changguo=唱过@58 changhui=唱会@58 changjian=唱见@58 changkai=唱开@58 chenguo=沉过@58 chenhui=沉会@58 " +
        "chenjian=沉见@58 chenkai=沉开@58 chiguo=吃过@58 chihui=吃会@58 chijian=吃见@58 chikai=吃开@58 chuanguo=穿过@58 " +
        "chuanhui=穿会@58 chuanjian=穿见@58 chuankai=穿开@58 chuguo=出过@58 chuhui=出会@58 chuiguo=锤过@58 chuihui=锤会@58 " +
        "chuijian=锤见@58 chuikai=锤开@58 chujian=出见@58 chukai=出开@58 cuoguo=搓过@58 cuohui=搓会@58 cuojian=搓见@58 " +
        "cuokai=搓开@58 daguo=打过@58 daguo=答过@58 dahui=打会@58 dahui=答会@58 daiguo=戴过@58 daihui=戴会@58 daijian=戴见@58 " +
        "daikai=戴开@58 dajian=打见@58 dajian=答见@58 dakai=答开@58 daoli=刀里@58 dengguo=等过@58 denghui=等会@58 " +
        "dengjian=等见@58 dengkai=等开@58 dieguo=叠过@58 diehui=叠会@58 diejian=叠见@58 diekai=叠开@58 dingguo=钉过@58 " +
        "dinghui=钉会@58 dingjian=钉见@58 dingkai=钉开@58 dongguo=动过@58 donghui=动会@58 dongjian=动见@58 dongkai=动开@58 " +
        "duanguo=端过@58 duanhui=端会@58 duanjian=端见@58 duankai=端开@58 duguo=读过@58 duhui=读会@58 dujian=读见@58 " +
        "dukai=读开@58 fangguo=放过@58 fanghui=放会@58 fangjian=放见@58 fangkai=放开@58 fanguo=翻过@58 fanhui=翻会@58 " +
        "fanjian=翻见@58 fankai=翻开@58 fuguo=浮过@58 fuhui=浮会@58 fujian=浮见@58 fukai=浮开@58 geiguo=给过@58 " +
        "geihui=给会@58 geijian=给见@58 geikai=给开@58 guaguo=刮过@58 guaguo=挂过@58 guahui=刮会@58 guahui=挂会@58 " +
        "guajian=刮见@58 guajian=挂见@58 guakai=刮开@58 guakai=挂开@58 gunguo=滚过@58 gunhui=滚会@58 gunjian=滚见@58 " +
        "gunkai=滚开@58 guoli=锅里@58 hanguo=喊过@58 hanhui=喊会@58 hanjian=喊见@58 hankai=喊开@58 heguo=喝过@58 " +
        "hehui=喝会@58 hejian=喝见@58 hekai=喝开@58 houguo=后过@58 houhui=后会@58 houjian=后见@58 houkai=后开@58 " +
        "huaguo=滑过@58 huaguo=画过@58 huahui=滑会@58 huahui=画会@58 huajian=滑见@58 huajian=画见@58 huakai=滑开@58 " +
        "huakai=画开@58 huangguo=晃过@58 huanghui=晃会@58 huangjian=晃见@58 huangkai=晃开@58",
        "jiangguo=降过@58 jianghui=降会@58 jiangjian=降见@58 jiangkai=降开@58 jianguo=剪过@58 jianhui=剪会@58 " +
        "jianjian=剪见@58 jiankai=剪开@58 jiaoguo=叫过@58 jiaoguo=教过@58 jiaohui=叫会@58 jiaohui=教会@58 jiaojian=叫见@58 " +
        "jiaojian=教见@58 jiaokai=叫开@58 jiaokai=教开@58 jieguo=接过@58 jieguo=解过@58 jiehui=接会@58 jiehui=解会@58 " +
        "jiejian=接见@58 jiejian=解见@58 jiekai=接开@58 jiekai=解开@58 jinguo=进过@58 jinhui=进会@58 jinjian=进见@58 " +
        "jinkai=进开@58 juanguo=卷过@58 juanhui=卷会@58 juanjian=卷见@58 juankai=卷开@58 juguo=举过@58 juhui=举会@58 " +
        "jujian=举见@58 jukai=举开@58 kaiguo=开过@58 kaijian=开见@58 kaikai=开开@58 kangguo=扛过@58 kanghui=扛会@58 " +
        "kangjian=扛见@58 kangkai=扛开@58 kanguo=看过@58 kanguo=砍过@58 kanhui=看会@58 kanhui=砍会@58 kanjian=砍见@58 " +
        "kankai=看开@58 kankai=砍开@58 kuguo=哭过@58 kuhui=哭会@58 kujian=哭见@58 kukai=哭开@58 kunguo=捆过@58 kunhui=捆会@58 " +
        "kunjian=捆见@58 kunkai=捆开@58 laguo=拉过@58 lahui=拉会@58 laiguo=来过@58 laihui=来会@58 laijian=来见@58 " +
        "laikai=来开@58 lajian=拉见@58 lakai=拉开@58 liguo=里过@58 lihui=里会@58 lijian=里见@58 likai=里开@58 luoguo=落过@58 " +
        "luohui=落会@58 luojian=落见@58 luokai=落开@58 maguo=抹过@58 mahui=抹会@58 maiguo=买过@58 maiguo=卖过@58 " +
        "maihui=买会@58 maihui=卖会@58 maijian=买见@58 maijian=卖见@58 maikai=买开@58 maikai=卖开@58 majian=抹见@58 " +
        "makai=抹开@58 naguo=拿过@58 nahui=拿会@58 najian=拿见@58 nakai=拿开@58 nieguo=捏过@58 niehui=捏会@58 niejian=捏见@58 " +
        "niekai=捏开@58 paguo=爬过@58 pahui=爬会@58 pajian=爬见@58 pakai=爬开@58 paoguo=抛过@58 paoguo=跑过@58 paohui=抛会@58 " +
        "paohui=跑会@58 paojian=抛见@58 paojian=跑见@58 paokai=抛开@58 paokai=跑开@58 pengguo=捧过@58 pengguo=碰过@58 " +
        "penghui=捧会@58 penghui=碰会@58 pengjian=捧见@58 pengjian=碰见@58 pengkai=捧开@58 pengkai=碰开@58 piaoguo=漂过@58 " +
        "piaohui=漂会@58 piaojian=漂见@58 piaokai=漂开@58 piguo=劈过@58 pihui=劈会@58 pijian=劈见@58 pikai=劈开@58 " +
        "qianguo=前过@58 qianhui=前会@58 qianjian=前见@58 qiankai=前开@58 qiaoguo=敲过@58 qiaohui=敲会@58 qiaojian=敲见@58 " +
        "qiaokai=敲开@58 qiguo=起过@58 qihui=起会@58 qijian=起见@58 qikai=起开@58 qingguo=请过@58 qinghui=请会@58 " +
        "qingjian=请见@58 qingkai=请开@58 quguo=去过@58 quhui=去会@58 qujian=去见@58 qukai=去开@58 rangguo=让过@58 " +
        "ranghui=让会@58 rangjian=让见@58 rangkai=让开@58 rengguo=扔过@58 renghui=扔会@58 rengjian=扔见@58 rengkai=扔开@58 " +
        "rouguo=揉过@58 rouhui=揉会@58 roujian=揉见@58 roukai=揉开@58 shangguo=上过@58 shanghui=上会@58 shangjian=上见@58 " +
        "shangkai=上开@58 shengguo=升过@58 shenghui=升会@58 shengjian=升见@58 shengkai=升开@58 shuaguo=刷过@58 " +
        "shuahui=刷会@58 shuajian=刷见@58 shuakai=刷开@58 shuiguo=睡过@58 shuihui=睡会@58 shuijian=睡见@58 shuikai=睡开@58 " +
        "shuoguo=说过@58 shuohui=说会@58 shuojian=说见@58 shuokai=说开@58 siguo=撕过@58 sihui=撕会@58 sijian=撕见@58 " +
        "sikai=撕开@58 songguo=送过@58 songhui=送会@58 songjian=送见@58 songkai=送开@58 suoguo=锁过@58 suohui=锁会@58 " +
        "suojian=锁见@58 suokai=锁开@58 taguo=踏过@58 tahui=踏会@58 taiguo=抬过@58 taihui=抬会@58 taijian=抬见@58 " +
        "taikai=抬开@58 tajian=踏见@58 takai=踏开@58 tangguo=躺过@58 tanghui=躺会@58 tangjian=躺见@58 tangkai=躺开@58 " +
        "tiaoguo=挑过@58 tiaoguo=跳过@58 tiaohui=挑会@58 tiaohui=跳会@58 tiaojian=挑见@58 tiaojian=跳见@58 tiaokai=挑开@58 " +
        "tiaokai=跳开@58 tieguo=贴过@58 tiehui=贴会@58 tiejian=贴见@58 tiekai=贴开@58 tiguo=提过@58 tiguo=踢过@58 " +
        "tihui=提会@58 tihui=踢会@58 tijian=提见@58 tijian=踢见@58 tikai=提开@58 tikai=踢开@58 tingguo=听过@58 " +
        "tinghui=听会@58 tingkai=听开@58 tuiguo=推过@58 tuihui=推会@58 tuijian=推见@58 tuikai=推开@58 tuoguo=托过@58 " +
        "tuoguo=脱过@58 tuohui=托会@58 tuohui=脱会@58 tuojian=托见@58 tuojian=脱见@58 tuokai=托开@58 tuokai=脱开@58 " +
        "waiguo=外过@58 waihui=外会@58 waijian=外见@58 waikai=外开@58 wanguo=玩过@58 wanhui=玩会@58 wanjian=玩见@58 " +
        "wankai=玩开@58 wanli=碗里@58 wenguo=问过@58 wenhui=问会@58 wenjian=问见@58 wenkai=问开@58 woguo=握过@58 " +
        "wohui=握会@58 wojian=握见@58 wokai=握开@58 xiaguo=下过@58 xiahui=下会@58 xiajian=下见@58 xiakai=下开@58 " +
        "xiangguo=想过@58 xianghui=想会@58 xiangjian=想见@58 xiangkai=想开@58 xiaoguo=笑过@58 xiaohui=笑会@58 " +
        "xiaojian=笑见@58 xiaokai=笑开@58 xieguo=写过@58 xiehui=写会@58 xiejian=写见@58 xiekai=写开@58 xiguo=洗过@58 " +
        "xiguo=系过@58 xihui=洗会@58 xihui=系会@58 xijian=洗见@58 xijian=系见@58 xikai=洗开@58 xikai=系开@58 xingguo=醒过@58 " +
        "xinghui=醒会@58 xingjian=醒见@58 xingkai=醒开@58 xuanguo=旋过@58 xuanhui=旋会@58 xuanjian=旋见@58 xuankai=旋开@58 " +
        "xueguo=削过@58 xueguo=学过@58 xuehui=削会@58 xuehui=学会@58 xuejian=削见@58 xuejian=学见@58 xuekai=削开@58 " +
        "xuekai=学开@58 yaoguo=摇过@58 yaohui=摇会@58 yaojian=摇见@58 yaokai=摇开@58 yiguo=移过@58 yihui=移会@58 " +
        "yijian=移见@58 yikai=移开@58 youguo=右过@58 youjian=右见@58 youkai=右开@58 yueguo=跃过@58 yuehui=跃会@58 " +
        "yuejian=跃见@58 yuekai=跃开@58 zaguo=砸过@58 zahui=砸会@58 zajian=砸见@58 zakai=砸开@58 zhaiguo=摘过@58 " +
        "zhaihui=摘会@58 zhaijian=摘见@58 zhaikai=摘开@58 zhanguo=站过@58 zhanhui=站会@58 zhanjian=站见@58 zhankai=站开@58 " +
        "zhaoguo=找过@58 zhaohui=找会@58 zhaojian=找见@58 zhaokai=找开@58 zheguo=折过@58 zhehui=折会@58 zhejian=折见@58 " +
        "zhekai=折开@58 zhenguo=振过@58 zhenhui=振会@58 zhenjian=振见@58 zhenkai=振开@58 zhuaguo=抓过@58 zhuahui=抓会@58 " +
        "zhuajian=抓见@58 zhuakai=抓开@58 zhuangguo=撞过@58 zhuanghui=撞会@58 zhuangjian=撞见@58 zhuangkai=撞开@58 " +
        "zhuanguo=转过@58 zhuanhui=转会@58 zhuanjian=转见@58 zhuankai=转开@58 zouguo=走过@58 zouhui=走会@58 zoujian=走见@58 " +
        "zoukai=走开@58 zuanguo=钻过@58 zuanhui=钻会@58 zuanjian=钻见@58 zuankai=钻开@58 zuoguo=做过@58 zuoguo=坐过@58 " +
        "zuoguo=左过@58 zuohui=做会@58 zuohui=坐会@58 zuohui=左会@58 zuojian=做见@58 zuojian=坐见@58 zuojian=左见@58 " +
        "zuokai=做开@58 zuokai=坐开@58 zuokai=左开@58 baiguoqu=摆过去@58 baijinqu=摆进去@58 bangguoqu=帮过去@58 " +
        "bangguoqu=绑过去@58 bangjinqu=帮进去@58 bangjinqu=绑进去@58 banguoqu=搬过去@58 banjinqu=搬进去@58 baobaoli=包包里@58 " +
        "baoguoqu=包过去@58 baoguoqu=抱过去@58 baojinqu=包进去@58 baojinqu=抱进去@58 beiguoqu=背过去@58 beijinqu=背进去@58 " +
        "beizili=被子里@58 bingxiangli=冰箱里@58 caguoqu=擦过去@58 cajinqu=擦进去@58 changguoqu=唱过去@58 changjinqu=唱进去@58 " +
        "chenguoqu=沉过去@58 chenjinqu=沉进去@58 chiguoqu=吃过去@58 chijinqu=吃进去@58 chuangdanli=床单里@58 " +
        "chuanguoqu=穿过去@58 chuanjinqu=穿进去@58 chuguoqu=出过去@58 chuiguoqu=锤过去@58 chuijinqu=锤进去@58 " +
        "chujinqu=出进去@58 cuoguoqu=搓过去@58 cuojinqu=搓进去@58 daguoqu=打过去@58 daguoqu=答过去@58 daiguoqu=戴过去@58 " +
        "daijinqu=戴进去@58 dajinqu=打进去@58 dajinqu=答进去@58 dengguoqu=等过去@58 dengjinqu=等进去@58 dianchili=电池里@58 " +
        "diannaoli=电脑里@58 dianshili=电视里@58 dieguoqu=叠过去@58 diejinqu=叠进去@58 dingguoqu=钉过去@58 dingjinqu=钉进去@58 " +
        "dongguoqu=动过去@58 dongjinqu=动进去@58 duanguoqu=端过去@58 duanjinqu=端进去@58 duguoqu=读过去@58 dujinqu=读进去@58 " +
        "erjili=耳机里@58 fangguoqu=放过去@58 fangjinqu=放进去@58 fanguoqu=翻过去@58 fanheli=饭盒里@58 fanjinqu=翻进去@58 " +
        "fuguoqu=浮过去@58 fujinqu=浮进去@58 geiguoqu=给过去@58 geijinqu=给进去@58 guaguoqu=刮过去@58 guaguoqu=挂过去@58 " +
        "guajinqu=刮进去@58 guajinqu=挂进去@58 gunguoqu=滚过去@58 gunjinqu=滚进去@58 hanguoqu=喊过去@58 hanjinqu=喊进去@58 " +
        "haodeya=好的呀@58 heguoqu=喝过去@58 hejinqu=喝进去@58 houguoqu=后过去@58 houjinqu=后进去@58 huaguoqu=滑过去@58 " +
        "huaguoqu=画过去@58 huajinqu=滑进去@58 huajinqu=画进去@58 huangguoqu=晃过去@58 huangjinqu=晃进去@58 jiandaoli=剪刀里@58 " +
        "jiangguoqu=降过去@58 jiangjinqu=降进去@58 jianguoqu=剪过去@58 jianjinqu=剪进去@58",
        "jianpanli=键盘里@58 jiaoguoqu=叫过去@58 jiaoguoqu=教过去@58 jiaojinqu=叫进去@58 jiaojinqu=教进去@58 jieguoqu=接过去@58 " +
        "jieguoqu=解过去@58 jiejinqu=接进去@58 jiejinqu=解进去@58 jinguoqu=进过去@58 jingzili=镜子里@58 jinjinqu=进进去@58 " +
        "juanguoqu=卷过去@58 juanjinqu=卷进去@58 juguoqu=举过去@58 jujinqu=举进去@58 kaiguoqu=开过去@58 kaijinqu=开进去@58 " +
        "kangguoqu=扛过去@58 kangjinqu=扛进去@58 kanguoqu=看过去@58 kanguoqu=砍过去@58 kanjinqu=看进去@58 kanjinqu=砍进去@58 " +
        "kongdiaoli=空调里@58 kuaizili=筷子里@58 kuguoqu=哭过去@58 kujinqu=哭进去@58 kunguoqu=捆过去@58 kunjinqu=捆进去@58 " +
        "kuzili=裤子里@58 laguoqu=拉过去@58 laiguoqu=来过去@58 laijinqu=来进去@58 lajinqu=拉进去@58 liguoqu=里过去@58 " +
        "lijinqu=里进去@58 luoguoqu=落过去@58 luojinqu=落进去@58 maguoqu=抹过去@58 maiguoqu=买过去@58 maiguoqu=卖过去@58 " +
        "maijinqu=买进去@58 maijinqu=卖进去@58 majinqu=抹进去@58 maojinli=毛巾里@58 maozili=帽子里@58 naguoqu=拿过去@58 " +
        "najinqu=拿进去@58 nieguoqu=捏过去@58 niejinqu=捏进去@58 paguoqu=爬过去@58 pajinqu=爬进去@58 panzili=盘子里@58 " +
        "paoguoqu=抛过去@58 paoguoqu=跑过去@58 paojinqu=抛进去@58 paojinqu=跑进去@58 pengguoqu=捧过去@58 pengguoqu=碰过去@58 " +
        "pengjinqu=捧进去@58 pengjinqu=碰进去@58 piaoguoqu=漂过去@58 piaojinqu=漂进去@58 piguoqu=劈过去@58 pijinqu=劈进去@58 " +
        "pingbanli=平板里@58 pingmuli=屏幕里@58 qianbaoli=钱包里@58 qianguoqu=前过去@58 qianjinqu=前进去@58 qiaoguoqu=敲过去@58 " +
        "qiaojinqu=敲进去@58 qiguoqu=起过去@58 qijinqu=起进去@58 qingguoqu=请过去@58 qingjinqu=请进去@58 quguoqu=去过去@58 " +
        "qujinqu=去进去@58 rangguoqu=让过去@58 rangjinqu=让进去@58 rengguoqu=扔过去@58 rengjinqu=扔进去@58 rouguoqu=揉过去@58 " +
        "roujinqu=揉进去@58 shangguoqu=上过去@58 shangjinqu=上进去@58 shaozili=勺子里@58 shengguoqu=升过去@58 " +
        "shengjinqu=升进去@58 shoubiaoli=手表里@58 shouhuanli=手环里@58 shoujili=手机里@58 shoutaoli=手套里@58 " +
        "shuaguoqu=刷过去@58 shuajinqu=刷进去@58 shubiaoli=鼠标里@58 shuibeili=水杯里@58 shuiguoqu=睡过去@58 " +
        "shuijinqu=睡进去@58 shuoguoqu=说过去@58 shuojinqu=说进去@58 shuzili=梳子里@58 siguoqu=撕过去@58 sijinqu=撕进去@58 " +
        "songguoqu=送过去@58 songjinqu=送进去@58 suoguoqu=锁过去@58 suojinqu=锁进去@58 taguoqu=踏过去@58 taiguoqu=抬过去@58 " +
        "taijinqu=抬进去@58 tajinqu=踏进去@58 tangguoqu=躺过去@58 tangjinqu=躺进去@58 tiaoguoqu=挑过去@58 tiaoguoqu=跳过去@58 " +
        "tiaojinqu=挑进去@58 tiaojinqu=跳进去@58 tieguoqu=贴过去@58 tiejinqu=贴进去@58 tiemoli=贴膜里@58 tiguoqu=提过去@58 " +
        "tiguoqu=踢过去@58 tijinqu=提进去@58 tijinqu=踢进去@58 tingguoqu=听过去@58 tingjinqu=听进去@58 tuiguoqu=推过去@58 " +
        "tuijinqu=推进去@58 tuoguoqu=托过去@58 tuoguoqu=脱过去@58 tuojinqu=托进去@58 tuojinqu=脱进去@58 waiguoqu=外过去@58 " +
        "waijinqu=外进去@58 wanguoqu=玩过去@58 wanjinqu=玩进去@58 wazili=袜子里@58 weijinli=围巾里@58 wenguoqu=问过去@58 " +
        "wenjinqu=问进去@58 woguoqu=握过去@58 wojinqu=握进去@58 xiaguoqu=下过去@58 xiajinqu=下进去@58 xiangguoqu=想过去@58 " +
        "xiangjili=相机里@58 xiangjinqu=想进去@58 xiaoguoqu=笑过去@58 xiaojinqu=笑进去@58 xieguoqu=写过去@58 xiejinqu=写进去@58 " +
        "xiezili=鞋子里@58 xiguoqu=洗过去@58 xiguoqu=系过去@58 xijinqu=洗进去@58 xijinqu=系进去@58 xingguoqu=醒过去@58 " +
        "xingjinqu=醒进去@58 xuanguoqu=旋过去@58 xuanjinqu=旋进去@58 xueguoqu=削过去@58 xueguoqu=学过去@58 xuejinqu=削进去@58 " +
        "xuejinqu=学进去@58 yanjingli=眼镜里@58 yaoguoqu=摇过去@58 yaojinqu=摇进去@58 yashuali=牙刷里@58 yifuli=衣服里@58 " +
        "yiguoqu=移过去@58 yijinqu=移进去@58 yinxiangli=音箱里@58 youguoqu=右过去@58 youjinqu=右进去@58 yueguoqu=跃过去@58 " +
        "yuejinqu=跃进去@58 yusanli=雨伞里@58 zaguoqu=砸过去@58 zajinqu=砸进去@58 zhaiguoqu=摘过去@58 zhaijinqu=摘进去@58 " +
        "zhanguoqu=站过去@58 zhanjinqu=站进去@58 zhaoguoqu=找过去@58 zhaojinqu=找进去@58 zheguoqu=折过去@58 zhejinqu=折进去@58 " +
        "zhenguoqu=振过去@58 zhenjinqu=振进去@58 zhijiali=支架里@58 zhuaguoqu=抓过去@58 zhuajinqu=抓进去@58 " +
        "zhuangguoqu=撞过去@58 zhuangjinqu=撞进去@58 zhuanguoqu=转过去@58 zhuanjinqu=转进去@58 zouguoqu=走过去@58 " +
        "zoujinqu=走进去@58 zuanguoqu=钻过去@58 zuanjinqu=钻进去@58 zuoguoqu=做过去@58 zuoguoqu=坐过去@58 zuoguoqu=左过去@58 " +
        "zuojinqu=做进去@58 zuojinqu=坐进去@58 zuojinqu=左进去@58 baohukeli=保护壳里@58 bijibenli=笔记本里@58 " +
        "chongdianqili=充电器里@58 dayinjili=打印机里@58 dianfanbaoli=电饭煲里@58 dianfengshanli=电风扇里@58 " +
        "ganghuamoli=钢化膜里@58 jiashiqili=加湿器里@58 jinghuaqili=净化器里@58 lushangxiaoxin=路上小心@58 luyouqili=路由器里@58 " +
        "reshuiqili=热水器里@58 saodijili=扫地机里@58 shujuxianli=数据线里@58 weiboluli=微波炉里@58 xianshiqili=显示器里@58 " +
        "xiyijili=洗衣机里@58 baba=八把@56 babao=八包@56 babei=八杯@56 baben=八本@56 babian=八遍@56 babu=八部@56 " +
        "bachang=八场@56 bache=八车@56 bachuang=八床@56 bachuang=八窗@56 baci=八次@56 bada=八答@56 badai=八袋@56 " +
        "badao=八道@56 badi=八滴@56 baduan=八段@56 badui=八堆@56 bafang=八房@56 bafen=八分@56 bafu=八幅@56 bage=八个@56 " +
        "bagen=八根@56 bahe=八盒@56 bahui=八回@56 baidong=摆懂@56 baizhe=摆着@56 baizou=摆走@56 bajian=八件@56 bajiao=八角@56 " +
        "bajie=八节@56 bajin=八斤@56 baju=八局@56 bake=八克@56 bake=八课@56 bake=八颗@56 bakuai=八块@56 bali=八粒@56 " +
        "bamen=八门@56 bami=八米@56 bamiao=八秒@56 bandong=搬懂@56 bangdong=帮懂@56 bangdong=绑懂@56 bangzhe=帮着@56 " +
        "bangzhe=绑着@56 bangzou=帮走@56 bangzou=绑走@56 banian=八年@56 banzhe=搬着@56 banzou=搬走@56 baodong=包懂@56 " +
        "baodong=抱懂@56 baozhe=包着@56 baozhe=抱着@56 baozou=包走@56 baozou=抱走@56 bapan=八盘@56 bapi=八批@56 " +
        "bapian=八片@56 bapian=八篇@56 baping=八瓶@56 baqun=八群@56 bashan=八扇@56 basheng=八升@56 bashou=八首@56 " +
        "bashu=八书@56 basui=八岁@56 batai=八台@56 batao=八套@56 bati=八题@56 batian=八天@56 batiao=八条@56 batuan=八团@56 " +
        "bawan=八碗@56 bawen=八问@56 baye=八页@56 bayi=八椅@56 bayuan=八元@56 bayue=八月@56 bazhang=八张@56 bazhang=八章@56 " +
        "bazheng=八帧@56 bazhi=八支@56 bazhi=八枝@56 bazhou=八周@56 bazhuo=八桌@56 beidong=背懂@56 beizhe=背着@56 " +
        "beizou=背走@56 cadong=擦懂@56 cazhe=擦着@56 cazou=擦走@56 changdong=唱懂@56 changzhe=唱着@56 changzou=唱走@56 " +
        "chendong=沉懂@56 chenzhe=沉着@56 chenzou=沉走@56 chidong=吃懂@56 chizhe=吃着@56 chizou=吃走@56 chuandong=穿懂@56 " +
        "chuanzhe=穿着@56 chuanzou=穿走@56 chudong=出懂@56 chuidong=锤懂@56 chuizhe=锤着@56 chuizou=锤走@56 chuzhe=出着@56 " +
        "chuzou=出走@56 cuodong=搓懂@56 cuozhe=搓着@56 cuozou=搓走@56 dadong=打懂@56 dadong=答懂@56 daidong=戴懂@56 " +
        "daizhe=戴着@56 daizou=戴走@56 daoxia=刀下@56 dazhe=打着@56 dazhe=答着@56 dazou=打走@56 dazou=答走@56 " +
        "dengdong=等懂@56 dengzhe=等着@56 dengzou=等走@56 diedong=叠懂@56 diezhe=叠着@56 diezou=叠走@56 dingdong=钉懂@56 " +
        "dingzhe=钉着@56 dingzou=钉走@56 dongdong=动懂@56 dongzhe=动着@56 dongzou=动走@56 duandong=端懂@56 duanzhe=端着@56 " +
        "duanzou=端走@56 dudong=读懂@56 duzhe=读着@56 duzou=读走@56 erba=二把@56 erbao=二包@56 erbei=二杯@56 erben=二本@56 " +
        "erbian=二遍@56 erbu=二部@56 erchang=二场@56 erche=二车@56 erchuang=二床@56 erchuang=二窗@56 erci=二次@56 " +
        "erda=二答@56 erdai=二袋@56 erdao=二道@56 erdi=二滴@56 erduan=二段@56 erdui=二堆@56 erfang=二房@56 erfen=二分@56 " +
        "erfu=二幅@56 erge=二个@56 ergen=二根@56 erhe=二盒@56 erhui=二回@56 erjian=二件@56 erjiao=二角@56 erjie=二节@56 " +
        "erjin=二斤@56 erju=二局@56 erke=二克@56 erke=二课@56 erke=二颗@56 erkuai=二块@56 erli=二粒@56 ermen=二门@56 " +
        "ermi=二米@56 ermiao=二秒@56 ernian=二年@56 erpan=二盘@56 erpi=二批@56 erpian=二片@56 erpian=二篇@56 erping=二瓶@56 " +
        "erqun=二群@56 ershan=二扇@56 ersheng=二升@56 ershou=二首@56 ershu=二书@56 ersui=二岁@56 ertai=二台@56 ertao=二套@56 " +
        "erti=二题@56 ertian=二天@56 ertiao=二条@56 ertuan=二团@56 erwan=二碗@56 erwen=二问@56 erye=二页@56 eryi=二椅@56 " +
        "eryuan=二元@56 eryue=二月@56 erzhang=二张@56 erzhang=二章@56 erzheng=二帧@56 erzhi=二支@56 erzhi=二枝@56 " +
        "erzhou=二周@56 erzhuo=二桌@56 fandong=翻懂@56 fangdong=放懂@56 fangzhe=放着@56 fangzou=放走@56 fanzhe=翻着@56 " +
        "fanzou=翻走@56 fudong=浮懂@56 fuzhe=浮着@56 fuzou=浮走@56 geba=各把@56 gebao=各包@56 gebei=各杯@56 geben=各本@56 " +
        "gebian=各遍@56 gebu=各部@56 gechang=各场@56",
        "geche=各车@56 gechuang=各床@56 gechuang=各窗@56 geci=各次@56 geda=各答@56 gedai=各袋@56 gedao=各道@56 gedi=各滴@56 " +
        "geduan=各段@56 gedui=各堆@56 gefang=各房@56 gefen=各分@56 gefu=各幅@56 gege=各个@56 gegen=各根@56 gehe=各盒@56 " +
        "gehui=各回@56 geidong=给懂@56 geizhe=给着@56 geizou=给走@56 gejian=各件@56 gejiao=各角@56 gejie=各节@56 " +
        "gejin=各斤@56 geju=各局@56 geke=各克@56 geke=各课@56 geke=各颗@56 gekuai=各块@56 geli=各粒@56 gemen=各门@56 " +
        "gemi=各米@56 gemiao=各秒@56 genian=各年@56 gepan=各盘@56 gepi=各批@56 gepian=各片@56 gepian=各篇@56 geping=各瓶@56 " +
        "gequn=各群@56 geshan=各扇@56 gesheng=各升@56 geshou=各首@56 geshu=各书@56 gesui=各岁@56 getai=各台@56 getao=各套@56 " +
        "geti=各题@56 getian=各天@56 getiao=各条@56 getuan=各团@56 gewan=各碗@56 gewen=各问@56 geye=各页@56 geyi=各椅@56 " +
        "geyuan=各元@56 geyue=各月@56 gezhang=各张@56 gezhang=各章@56 gezheng=各帧@56 gezhi=各支@56 gezhi=各枝@56 " +
        "gezhou=各周@56 gezhuo=各桌@56 guadong=刮懂@56 guadong=挂懂@56 guazhe=刮着@56 guazhe=挂着@56 guazou=刮走@56 " +
        "guazou=挂走@56 gundong=滚懂@56 gunzhe=滚着@56 gunzou=滚走@56 guoxia=锅下@56 handong=喊懂@56 hanzhe=喊着@56 " +
        "hanzou=喊走@56 hedong=喝懂@56 hezhe=喝着@56 hezou=喝走@56 houdong=后懂@56 houzhe=后着@56 houzou=后走@56 " +
        "huadong=滑懂@56 huadong=画懂@56 huangdong=晃懂@56 huangzhe=晃着@56 huangzou=晃走@56 huazhe=滑着@56 huazhe=画着@56 " +
        "huazou=滑走@56 huazou=画走@56 jiandong=剪懂@56 jiangdong=降懂@56 jiangzhe=降着@56 jiangzou=降走@56 jianzhe=剪着@56 " +
        "jianzou=剪走@56 jiaodong=叫懂@56 jiaodong=教懂@56 jiaozhe=叫着@56 jiaozhe=教着@56 jiaozou=叫走@56 jiaozou=教走@56 " +
        "jiba=几把@56 jibao=几包@56 jibei=几杯@56 jiben=几本@56 jibian=几遍@56 jibu=几部@56 jichang=几场@56 jiche=几车@56 " +
        "jichuang=几床@56 jichuang=几窗@56 jici=几次@56 jida=几答@56 jidai=几袋@56 jidao=几道@56 jidi=几滴@56 jiduan=几段@56 " +
        "jidui=几堆@56 jiedong=接懂@56 jiedong=解懂@56 jiezhe=解着@56 jiezou=接走@56 jiezou=解走@56 jifang=几房@56 " +
        "jifen=几分@56 jifu=几幅@56 jigen=几根@56 jihe=几盒@56 jihui=几回@56 jijian=几件@56 jijiao=几角@56 jijie=几节@56 " +
        "jijin=几斤@56 jiju=几局@56 jike=几克@56 jike=几课@56 jike=几颗@56 jikuai=几块@56 jili=几粒@56 jimen=几门@56 " +
        "jimi=几米@56 jimiao=几秒@56 jindong=进懂@56 jinian=几年@56 jinzhe=进着@56 jinzou=进走@56 jipan=几盘@56 jipi=几批@56 " +
        "jipian=几片@56 jipian=几篇@56 jiping=几瓶@56 jiqun=几群@56 jishan=几扇@56 jisheng=几升@56 jishou=几首@56 " +
        "jishu=几书@56 jisui=几岁@56 jitai=几台@56 jitao=几套@56 jiti=几题@56 jitian=几天@56 jitiao=几条@56 jituan=几团@56 " +
        "jiuba=九把@56 jiubao=九包@56 jiubei=九杯@56 jiuben=九本@56 jiubian=九遍@56 jiubu=九部@56 jiuchang=九场@56 " +
        "jiuche=九车@56 jiuchuang=九床@56 jiuchuang=九窗@56 jiuci=九次@56 jiuda=九答@56 jiudai=九袋@56 jiudao=九道@56 " +
        "jiudi=九滴@56 jiuduan=九段@56 jiudui=九堆@56 jiufang=九房@56 jiufen=九分@56 jiufu=九幅@56 jiuge=九个@56 " +
        "jiugen=九根@56 jiuhe=九盒@56 jiuhui=九回@56 jiujian=九件@56 jiujiao=九角@56 jiujie=九节@56 jiujin=九斤@56 " +
        "jiuju=九局@56 jiuke=九克@56 jiuke=九课@56 jiuke=九颗@56 jiukuai=九块@56 jiuli=九粒@56 jiumen=九门@56 jiumi=九米@56 " +
        "jiumiao=九秒@56 jiunian=九年@56 jiupan=九盘@56 jiupi=九批@56 jiupian=九片@56 jiupian=九篇@56 jiuping=九瓶@56 " +
        "jiuqun=九群@56 jiushan=九扇@56 jiusheng=九升@56 jiushou=九首@56 jiushu=九书@56 jiusui=九岁@56 jiutai=九台@56 " +
        "jiutao=九套@56 jiuti=九题@56 jiutian=九天@56 jiutiao=九条@56 jiutuan=九团@56 jiuwan=九碗@56 jiuwen=九问@56 " +
        "jiuye=九页@56 jiuyi=九椅@56 jiuyuan=九元@56 jiuyue=九月@56 jiuzhang=九张@56 jiuzhang=九章@56 jiuzheng=九帧@56 " +
        "jiuzhi=九支@56 jiuzhi=九枝@56 jiuzhou=九周@56 jiuzhuo=九桌@56 jiwan=几碗@56 jiwen=几问@56 jiye=几页@56 jiyi=几椅@56 " +
        "jiyuan=几元@56 jiyue=几月@56 jizhang=几张@56 jizhang=几章@56 jizheng=几帧@56 jizhi=几支@56 jizhi=几枝@56 " +
        "jizhou=几周@56 jizhuo=几桌@56 juandong=卷懂@56 juanzhe=卷着@56 juanzou=卷走@56 judong=举懂@56 juzhe=举着@56 " +
        "juzou=举走@56 kaidong=开懂@56 kaizhe=开着@56 kaizou=开走@56 kandong=看懂@56 kandong=砍懂@56 kangdong=扛懂@56 " +
        "kangzhe=扛着@56 kangzou=扛走@56 kanzhe=看着@56 kanzhe=砍着@56 kanzou=看走@56 kanzou=砍走@56 kudong=哭懂@56 " +
        "kundong=捆懂@56 kunzhe=捆着@56 kunzou=捆走@56 kuzhe=哭着@56 kuzou=哭走@56 ladong=拉懂@56 laidong=来懂@56 " +
        "laizhe=来着@56 laizou=来走@56 lazhe=拉着@56 lazou=拉走@56 liangba=两把@56 liangbao=两包@56 liangbei=两杯@56 " +
        "liangben=两本@56 liangbian=两遍@56 liangbu=两部@56 liangchang=两场@56 liangche=两车@56 liangchuang=两床@56 " +
        "liangchuang=两窗@56 liangci=两次@56 liangda=两答@56 liangdai=两袋@56 liangdao=两道@56 liangdi=两滴@56 " +
        "liangduan=两段@56 liangdui=两堆@56 liangfang=两房@56 liangfen=两分@56 liangfu=两幅@56 lianggen=两根@56 " +
        "lianghe=两盒@56 lianghui=两回@56 liangjian=两件@56 liangjiao=两角@56 liangjie=两节@56 liangjin=两斤@56 " +
        "liangju=两局@56 liangke=两克@56 liangke=两课@56 liangke=两颗@56 liangkuai=两块@56 liangli=两粒@56 liangmen=两门@56 " +
        "liangmi=两米@56 liangmiao=两秒@56 liangnian=两年@56 liangpan=两盘@56 liangpi=两批@56 liangpian=两片@56 " +
        "liangpian=两篇@56 liangping=两瓶@56 liangqun=两群@56 liangshan=两扇@56 liangsheng=两升@56 liangshou=两首@56 " +
        "liangshu=两书@56 liangsui=两岁@56 liangtai=两台@56 liangtao=两套@56 liangti=两题@56 liangtian=两天@56 " +
        "liangtiao=两条@56 liangtuan=两团@56 liangwan=两碗@56 liangwen=两问@56 liangye=两页@56 liangyi=两椅@56 " +
        "liangyuan=两元@56 liangyue=两月@56 liangzhang=两张@56 liangzhang=两章@56 liangzheng=两帧@56 liangzhi=两支@56 " +
        "liangzhi=两枝@56 liangzhou=两周@56 liangzhuo=两桌@56 lidong=里懂@56 liuba=六把@56 liubao=六包@56 liubei=六杯@56 " +
        "liuben=六本@56 liubian=六遍@56 liubu=六部@56 liuchang=六场@56 liuche=六车@56 liuchuang=六床@56 liuchuang=六窗@56 " +
        "liuci=六次@56 liuda=六答@56 liudai=六袋@56 liudao=六道@56 liudi=六滴@56 liuduan=六段@56 liudui=六堆@56 " +
        "liufang=六房@56 liufen=六分@56 liufu=六幅@56 liuge=六个@56 liugen=六根@56 liuhe=六盒@56 liuhui=六回@56 " +
        "liujian=六件@56 liujiao=六角@56 liujie=六节@56 liujin=六斤@56 liuju=六局@56 liuke=六克@56 liuke=六课@56 " +
        "liuke=六颗@56 liukuai=六块@56 liuli=六粒@56 liumen=六门@56 liumi=六米@56 liumiao=六秒@56 liunian=六年@56 " +
        "liupan=六盘@56 liupi=六批@56 liupian=六片@56 liupian=六篇@56 liuping=六瓶@56 liuqun=六群@56 liushan=六扇@56 " +
        "liusheng=六升@56 liushou=六首@56 liushu=六书@56 liusui=六岁@56 liutai=六台@56 liutao=六套@56 liuti=六题@56 " +
        "liutian=六天@56 liutiao=六条@56 liutuan=六团@56 liuwan=六碗@56 liuwen=六问@56 liuye=六页@56 liuyi=六椅@56 " +
        "liuyuan=六元@56 liuyue=六月@56 liuzhang=六张@56 liuzhang=六章@56 liuzheng=六帧@56 liuzhi=六支@56 liuzhi=六枝@56 " +
        "liuzhou=六周@56 liuzhuo=六桌@56 lizhe=里着@56 lizou=里走@56 luodong=落懂@56 luozhe=落着@56 luozou=落走@56 " +
        "madong=抹懂@56 maidong=买懂@56 maidong=卖懂@56 maizhe=买着@56 maizhe=卖着@56 maizou=买走@56 maizou=卖走@56 " +
        "mazhe=抹着@56 mazou=抹走@56 meiba=每把@56 meibao=每包@56 meibei=每杯@56 meiben=每本@56 meibian=每遍@56 meibu=每部@56 " +
        "meichang=每场@56 meiche=每车@56 meichuang=每床@56 meichuang=每窗@56 meici=每次@56 meida=每答@56 meidai=每袋@56 " +
        "meidao=每道@56 meidi=每滴@56 meiduan=每段@56 meidui=每堆@56 meifang=每房@56 meifen=每分@56 meifu=每幅@56 " +
        "meigen=每根@56 meihe=每盒@56 meihui=每回@56",
        "meijian=每件@56 meijiao=每角@56 meijie=每节@56 meijin=每斤@56 meiju=每局@56 meike=每克@56 meike=每课@56 " +
        "meike=每颗@56 meikuai=每块@56 meili=每粒@56 meimen=每门@56 meimi=每米@56 meimiao=每秒@56 meinian=每年@56 " +
        "meipan=每盘@56 meipi=每批@56 meipian=每片@56 meipian=每篇@56 meiping=每瓶@56 meiqun=每群@56 meishan=每扇@56 " +
        "meisheng=每升@56 meishou=每首@56 meishu=每书@56 meisui=每岁@56 meitai=每台@56 meitao=每套@56 meiti=每题@56 " +
        "meitian=每天@56 meitiao=每条@56 meituan=每团@56 meiwan=每碗@56 meiwen=每问@56 meiye=每页@56 meiyi=每椅@56 " +
        "meiyuan=每元@56 meiyue=每月@56 meizhang=每张@56 meizhang=每章@56 meizheng=每帧@56 meizhi=每支@56 meizhi=每枝@56 " +
        "meizhou=每周@56 meizhuo=每桌@56 mouba=某把@56 moubao=某包@56 moubei=某杯@56 mouben=某本@56 moubian=某遍@56 " +
        "moubu=某部@56 mouchang=某场@56 mouche=某车@56 mouchuang=某床@56 mouchuang=某窗@56 mouci=某次@56 mouda=某答@56 " +
        "moudai=某袋@56 moudao=某道@56 moudi=某滴@56 mouduan=某段@56 moudui=某堆@56 moufang=某房@56 moufen=某分@56 " +
        "moufu=某幅@56 mougen=某根@56 mouhe=某盒@56 mouhui=某回@56 moujian=某件@56 moujiao=某角@56 moujie=某节@56 " +
        "moujin=某斤@56 mouju=某局@56 mouke=某克@56 mouke=某课@56 mouke=某颗@56 moukuai=某块@56 mouli=某粒@56 moumen=某门@56 " +
        "moumi=某米@56 moumiao=某秒@56 mounian=某年@56 moupan=某盘@56 moupi=某批@56 moupian=某片@56 moupian=某篇@56 " +
        "mouping=某瓶@56 mouqun=某群@56 moushan=某扇@56 mousheng=某升@56 moushou=某首@56 moushu=某书@56 mousui=某岁@56 " +
        "moutai=某台@56 moutao=某套@56 mouti=某题@56 moutian=某天@56 moutiao=某条@56 moutuan=某团@56 mouwan=某碗@56 " +
        "mouwen=某问@56 mouye=某页@56 mouyi=某椅@56 mouyuan=某元@56 mouyue=某月@56 mouzhang=某张@56 mouzhang=某章@56 " +
        "mouzheng=某帧@56 mouzhi=某支@56 mouzhi=某枝@56 mouzhou=某周@56 mouzhuo=某桌@56 naba=哪把@56 naba=那把@56 " +
        "nabao=哪包@56 nabao=那包@56 nabei=哪杯@56 nabei=那杯@56 naben=哪本@56 naben=那本@56 nabian=哪遍@56 nabian=那遍@56 " +
        "nabu=哪部@56 nabu=那部@56 nachang=哪场@56 nachang=那场@56 nache=哪车@56 nache=那车@56 nachuang=哪床@56 " +
        "nachuang=哪窗@56 nachuang=那床@56 nachuang=那窗@56 naci=哪次@56 nada=哪答@56 nada=那答@56 nadai=哪袋@56 " +
        "nadai=那袋@56 nadao=哪道@56 nadao=那道@56 nadi=哪滴@56 nadi=那滴@56 nadong=拿懂@56 naduan=哪段@56 naduan=那段@56 " +
        "nadui=哪堆@56 nadui=那堆@56 nafang=哪房@56 nafang=那房@56 nafen=哪分@56 nafen=那分@56 nafu=哪幅@56 nafu=那幅@56 " +
        "nagen=哪根@56 nagen=那根@56 nahe=哪盒@56 nahe=那盒@56 nahui=哪回@56 nahui=那回@56 najian=哪件@56 najian=那件@56 " +
        "najiao=哪角@56 najiao=那角@56 najie=哪节@56 najie=那节@56 najin=哪斤@56 najin=那斤@56 naju=哪局@56 naju=那局@56 " +
        "nake=哪克@56 nake=哪课@56 nake=哪颗@56 nake=那克@56 nake=那课@56 nake=那颗@56 nakuai=哪块@56 nakuai=那块@56 " +
        "nali=哪粒@56 nali=那粒@56 namen=哪门@56 namen=那门@56 nami=哪米@56 nami=那米@56 namiao=哪秒@56 namiao=那秒@56 " +
        "nanian=哪年@56 nanian=那年@56 napan=哪盘@56 napan=那盘@56 napi=哪批@56 napi=那批@56 napian=哪片@56 napian=哪篇@56 " +
        "napian=那片@56 napian=那篇@56 naping=哪瓶@56 naping=那瓶@56 naqun=哪群@56 naqun=那群@56 nashan=哪扇@56 " +
        "nashan=那扇@56 nasheng=哪升@56 nasheng=那升@56 nashou=哪首@56 nashou=那首@56 nashu=哪书@56 nashu=那书@56 " +
        "nasui=哪岁@56 nasui=那岁@56 natai=哪台@56 natai=那台@56 natao=哪套@56 natao=那套@56 nati=哪题@56 nati=那题@56 " +
        "natian=哪天@56 natian=那天@56 natiao=哪条@56 natiao=那条@56 natuan=哪团@56 natuan=那团@56 nawan=哪碗@56 " +
        "nawan=那碗@56 nawen=哪问@56 nawen=那问@56 naye=哪页@56 naye=那页@56 nayi=哪椅@56 nayi=那椅@56 nayuan=哪元@56 " +
        "nayuan=那元@56 nayue=哪月@56 nayue=那月@56 nazhang=哪张@56 nazhang=哪章@56 nazhang=那张@56 nazhang=那章@56 " +
        "nazhe=拿着@56 nazheng=哪帧@56 nazheng=那帧@56 nazhi=哪支@56 nazhi=哪枝@56 nazhi=那支@56 nazhi=那枝@56 nazhou=哪周@56 " +
        "nazhou=那周@56 nazhuo=哪桌@56 nazhuo=那桌@56 nazou=拿走@56 niedong=捏懂@56 niezhe=捏着@56 niezou=捏走@56 " +
        "padong=爬懂@56 paodong=抛懂@56 paodong=跑懂@56 paozhe=抛着@56 paozhe=跑着@56 paozou=抛走@56 paozou=跑走@56 " +
        "pazhe=爬着@56 pazou=爬走@56 pengdong=捧懂@56 pengdong=碰懂@56 pengzhe=捧着@56 pengzhe=碰着@56 pengzou=捧走@56 " +
        "pengzou=碰走@56 piaodong=漂懂@56 piaozhe=漂着@56 piaozou=漂走@56 pidong=劈懂@56 pizhe=劈着@56 pizou=劈走@56 " +
        "qiandong=前懂@56 qianzhe=前着@56 qianzou=前走@56 qiaodong=敲懂@56 qiaozhe=敲着@56 qiaozou=敲走@56 qiba=七把@56 " +
        "qibao=七包@56 qibei=七杯@56 qiben=七本@56 qibian=七遍@56 qibu=七部@56 qichang=七场@56 qiche=七车@56 qichuang=七床@56 " +
        "qichuang=七窗@56 qici=七次@56 qida=七答@56 qidai=七袋@56 qidao=七道@56 qidi=七滴@56 qidong=起懂@56 qiduan=七段@56 " +
        "qidui=七堆@56 qifang=七房@56 qifen=七分@56 qifu=七幅@56 qige=七个@56 qigen=七根@56 qihe=七盒@56 qihui=七回@56 " +
        "qijian=七件@56 qijiao=七角@56 qijie=七节@56 qijin=七斤@56 qiju=七局@56 qike=七克@56 qike=七课@56 qike=七颗@56 " +
        "qikuai=七块@56 qili=七粒@56 qimen=七门@56 qimi=七米@56 qimiao=七秒@56 qingdong=请懂@56 qingzhe=请着@56 " +
        "qingzou=请走@56 qinian=七年@56 qipan=七盘@56 qipi=七批@56 qipian=七片@56 qipian=七篇@56 qiping=七瓶@56 qiqun=七群@56 " +
        "qishan=七扇@56 qisheng=七升@56 qishou=七首@56 qishu=七书@56 qisui=七岁@56 qitai=七台@56 qitao=七套@56 qiti=七题@56 " +
        "qitian=七天@56 qitiao=七条@56 qituan=七团@56 qiwan=七碗@56 qiwen=七问@56 qiye=七页@56 qiyi=七椅@56 qiyuan=七元@56 " +
        "qiyue=七月@56 qizhang=七张@56 qizhang=七章@56 qizhe=起着@56 qizheng=七帧@56 qizhi=七支@56 qizhi=七枝@56 " +
        "qizhou=七周@56 qizhuo=七桌@56 qizou=起走@56 qudong=去懂@56 quzhe=去着@56 quzou=去走@56 rangdong=让懂@56 " +
        "rangzhe=让着@56 rangzou=让走@56 rengdong=扔懂@56 rengzhe=扔着@56 rengzou=扔走@56 roudong=揉懂@56 rouzhe=揉着@56 " +
        "rouzou=揉走@56 sanba=三把@56 sanbei=三杯@56 sanben=三本@56 sanbian=三遍@56 sanbu=三部@56 sanchang=三场@56 " +
        "sanche=三车@56 sanchuang=三床@56 sanchuang=三窗@56 sanci=三次@56 sanda=三答@56 sandai=三袋@56 sandao=三道@56 " +
        "sandi=三滴@56 sanduan=三段@56 sandui=三堆@56 sanfang=三房@56 sanfen=三分@56 sanfu=三幅@56 sangen=三根@56 " +
        "sanhe=三盒@56 sanhui=三回@56 sanjian=三件@56 sanjiao=三角@56 sanjie=三节@56 sanjin=三斤@56 sanju=三局@56 " +
        "sanke=三克@56 sanke=三课@56 sanke=三颗@56 sankuai=三块@56 sanli=三粒@56 sanmen=三门@56 sanmi=三米@56 sanmiao=三秒@56 " +
        "sannian=三年@56 sanpan=三盘@56 sanpi=三批@56 sanpian=三片@56 sanpian=三篇@56 sanping=三瓶@56 sanqun=三群@56 " +
        "sanshan=三扇@56 sansheng=三升@56 sanshou=三首@56 sanshu=三书@56 sansui=三岁@56 santai=三台@56 santao=三套@56 " +
        "santi=三题@56 santian=三天@56 santiao=三条@56 santuan=三团@56 sanwan=三碗@56 sanwen=三问@56 sanye=三页@56 " +
        "sanyi=三椅@56 sanyuan=三元@56 sanyue=三月@56 sanzhang=三张@56 sanzhang=三章@56 sanzheng=三帧@56 sanzhi=三支@56 " +
        "sanzhi=三枝@56 sanzhou=三周@56 sanzhuo=三桌@56 shangdong=上懂@56 shangzhe=上着@56 shangzou=上走@56 " +
        "shengdong=升懂@56 shengzhe=升着@56 shengzou=升走@56 shiba=十把@56 shibao=十包@56 shibei=十杯@56 shiben=十本@56 " +
        "shibian=十遍@56 shibu=十部@56 shichang=十场@56 shiche=十车@56 shichuang=十床@56 shichuang=十窗@56 shici=十次@56 " +
        "shida=十答@56 shidai=十袋@56 shidao=十道@56 shidi=十滴@56",
        "shiduan=十段@56 shidui=十堆@56 shifang=十房@56 shifu=十幅@56 shige=十个@56 shigen=十根@56 shihe=十盒@56 " +
        "shihui=十回@56 shijian=十件@56 shijiao=十角@56 shijie=十节@56 shijin=十斤@56 shiju=十局@56 shike=十克@56 " +
        "shike=十课@56 shike=十颗@56 shikuai=十块@56 shili=十粒@56 shimen=十门@56 shimi=十米@56 shimiao=十秒@56 " +
        "shinian=十年@56 shipan=十盘@56 shipi=十批@56 shipian=十片@56 shipian=十篇@56 shiping=十瓶@56 shiqun=十群@56 " +
        "shishan=十扇@56 shisheng=十升@56 shishou=十首@56 shishu=十书@56 shisui=十岁@56 shitai=十台@56 shitao=十套@56 " +
        "shiti=十题@56 shitian=十天@56 shitiao=十条@56 shituan=十团@56 shiwan=十碗@56 shiwen=十问@56 shiye=十页@56 " +
        "shiyi=十椅@56 shiyuan=十元@56 shiyue=十月@56 shizhang=十张@56 shizhang=十章@56 shizheng=十帧@56 shizhi=十支@56 " +
        "shizhi=十枝@56 shizhou=十周@56 shizhuo=十桌@56 shuadong=刷懂@56 shuazhe=刷着@56 shuazou=刷走@56 shuidong=睡懂@56 " +
        "shuizhe=睡着@56 shuizou=睡走@56 shuodong=说懂@56 shuozhe=说着@56 shuozou=说走@56 siba=四把@56 sibao=四包@56 " +
        "sibei=四杯@56 siben=四本@56 sibian=四遍@56 sibu=四部@56 sichang=四场@56 siche=四车@56 sichuang=四床@56 " +
        "sichuang=四窗@56 sici=四次@56 sida=四答@56 sidai=四袋@56 sidao=四道@56 sidi=四滴@56 sidong=撕懂@56 siduan=四段@56 " +
        "sidui=四堆@56 sifang=四房@56 sifen=四分@56 sifu=四幅@56 sige=四个@56 sigen=四根@56 sihe=四盒@56 sihui=四回@56 " +
        "sijian=四件@56 sijiao=四角@56 sijie=四节@56 sijin=四斤@56 siju=四局@56 sike=四克@56 sike=四课@56 sike=四颗@56 " +
        "sikuai=四块@56 sili=四粒@56 simen=四门@56 simi=四米@56 simiao=四秒@56 sinian=四年@56 sipan=四盘@56 sipi=四批@56 " +
        "sipian=四片@56 sipian=四篇@56 siping=四瓶@56 siqun=四群@56 sishan=四扇@56 sisheng=四升@56 sishou=四首@56 " +
        "sishu=四书@56 sisui=四岁@56 sitai=四台@56 sitao=四套@56 siti=四题@56 sitian=四天@56 sitiao=四条@56 situan=四团@56 " +
        "siwan=四碗@56 siwen=四问@56 siye=四页@56 siyi=四椅@56 siyuan=四元@56 siyue=四月@56 sizhang=四张@56 sizhang=四章@56 " +
        "sizhe=撕着@56 sizheng=四帧@56 sizhi=四支@56 sizhi=四枝@56 sizhou=四周@56 sizhuo=四桌@56 sizou=撕走@56 " +
        "songdong=送懂@56 songzhe=送着@56 songzou=送走@56 suodong=锁懂@56 suozhe=锁着@56 suozou=锁走@56 tadong=踏懂@56 " +
        "taidong=抬懂@56 taizhe=抬着@56 taizou=抬走@56 tangdong=躺懂@56 tangzhe=躺着@56 tangzou=躺走@56 tazhe=踏着@56 " +
        "tazou=踏走@56 tiaodong=挑懂@56 tiaodong=跳懂@56 tiaozhe=挑着@56 tiaozhe=跳着@56 tiaozou=挑走@56 tiaozou=跳走@56 " +
        "tidong=提懂@56 tidong=踢懂@56 tiedong=贴懂@56 tiezhe=贴着@56 tiezou=贴走@56 tingdong=听懂@56 tingzhe=听着@56 " +
        "tingzou=听走@56 tizhe=提着@56 tizhe=踢着@56 tizou=提走@56 tizou=踢走@56 tuidong=推懂@56 tuizhe=推着@56 " +
        "tuizou=推走@56 tuodong=托懂@56 tuodong=脱懂@56 tuozhe=托着@56 tuozhe=脱着@56 tuozou=托走@56 tuozou=脱走@56 " +
        "waidong=外懂@56 waizhe=外着@56 waizou=外走@56 wandong=玩懂@56 wanxia=碗下@56 wanzhe=玩着@56 wanzou=玩走@56 " +
        "wendong=问懂@56 wenzhe=问着@56 wenzou=问走@56 wodong=握懂@56 wozhe=握着@56 wozou=握走@56 wuba=五把@56 wubao=五包@56 " +
        "wubei=五杯@56 wuben=五本@56 wubian=五遍@56 wubu=五部@56 wuchang=五场@56 wuche=五车@56 wuchuang=五床@56 " +
        "wuchuang=五窗@56 wuci=五次@56 wuda=五答@56 wudai=五袋@56 wudao=五道@56 wudi=五滴@56 wuduan=五段@56 wudui=五堆@56 " +
        "wufang=五房@56 wufen=五分@56 wufu=五幅@56 wuge=五个@56 wugen=五根@56 wuhe=五盒@56 wuhui=五回@56 wujian=五件@56 " +
        "wujiao=五角@56 wujie=五节@56 wujin=五斤@56 wuju=五局@56 wuke=五克@56 wuke=五课@56 wuke=五颗@56 wukuai=五块@56 " +
        "wuli=五粒@56 wumen=五门@56 wumi=五米@56 wumiao=五秒@56 wunian=五年@56 wupan=五盘@56 wupi=五批@56 wupian=五片@56 " +
        "wupian=五篇@56 wuping=五瓶@56 wuqun=五群@56 wushan=五扇@56 wusheng=五升@56 wushou=五首@56 wushu=五书@56 " +
        "wusui=五岁@56 wutai=五台@56 wutao=五套@56 wuti=五题@56 wutian=五天@56 wutiao=五条@56 wutuan=五团@56 wuwan=五碗@56 " +
        "wuwen=五问@56 wuye=五页@56 wuyi=五椅@56 wuyuan=五元@56 wuyue=五月@56 wuzhang=五张@56 wuzhang=五章@56 wuzheng=五帧@56 " +
        "wuzhi=五支@56 wuzhi=五枝@56 wuzhou=五周@56 wuzhuo=五桌@56 xiadong=下懂@56 xiangdong=想懂@56 xiangzhe=想着@56 " +
        "xiangzou=想走@56 xiaodong=笑懂@56 xiaozhe=笑着@56 xiaozou=笑走@56 xiazhe=下着@56 xiazou=下走@56 xidong=洗懂@56 " +
        "xidong=系懂@56 xiedong=写懂@56 xiezhe=写着@56 xiezou=写走@56 xingdong=醒懂@56 xingzhe=醒着@56 xingzou=醒走@56 " +
        "xizhe=洗着@56 xizhe=系着@56 xizou=洗走@56 xizou=系走@56 xuandong=旋懂@56 xuanzhe=旋着@56 xuanzou=旋走@56 " +
        "xuedong=削懂@56 xuedong=学懂@56 xuezhe=削着@56 xuezhe=学着@56 xuezou=削走@56 xuezou=学走@56 yaodong=摇懂@56 " +
        "yaozhe=摇着@56 yaozou=摇走@56 yiba=一把@56 yibao=一包@56 yibei=一杯@56 yiben=一本@56 yichang=一场@56 yiche=一车@56 " +
        "yichuang=一床@56 yichuang=一窗@56 yida=一答@56 yidai=一袋@56 yidao=一道@56 yidi=一滴@56 yidong=移懂@56 " +
        "yiduan=一段@56 yidui=一堆@56 yifang=一房@56 yifen=一分@56 yifu=一幅@56 yigen=一根@56 yihe=一盒@56 yihui=一回@56 " +
        "yijian=一件@56 yijiao=一角@56 yijie=一节@56 yijin=一斤@56 yiju=一局@56 yike=一克@56 yike=一课@56 yike=一颗@56 " +
        "yili=一粒@56 yimen=一门@56 yimi=一米@56 yimiao=一秒@56 yinian=一年@56 yipan=一盘@56 yipi=一批@56 yipian=一片@56 " +
        "yipian=一篇@56 yiping=一瓶@56 yiqun=一群@56 yishan=一扇@56 yisheng=一升@56 yishou=一首@56 yishu=一书@56 " +
        "yisui=一岁@56 yitao=一套@56 yiti=一题@56 yitian=一天@56 yitiao=一条@56 yituan=一团@56 yiwan=一碗@56 yiwen=一问@56 " +
        "yiye=一页@56 yiyi=一椅@56 yiyuan=一元@56 yiyue=一月@56 yizhang=一张@56 yizhang=一章@56 yizhe=移着@56 yizheng=一帧@56 " +
        "yizhi=一支@56 yizhi=一枝@56 yizhou=一周@56 yizhuo=一桌@56 yizou=移走@56 youdong=右懂@56 youzhe=右着@56 " +
        "youzou=右走@56 yuedong=跃懂@56 yuezhe=跃着@56 yuezou=跃走@56 zadong=砸懂@56 zazhe=砸着@56 zazou=砸走@56 " +
        "zhaidong=摘懂@56 zhaizhe=摘着@56 zhaizou=摘走@56 zhandong=站懂@56 zhanzhe=站着@56 zhanzou=站走@56 zhaodong=找懂@56 " +
        "zhaozhe=找着@56 zhaozou=找走@56 zheba=这把@56 zhebao=这包@56 zhebei=这杯@56 zheben=这本@56 zhebian=这遍@56 " +
        "zhebu=这部@56 zhechang=这场@56 zheche=这车@56 zhechuang=这床@56 zhechuang=这窗@56 zheda=这答@56 zhedai=这袋@56 " +
        "zhedao=这道@56 zhedi=这滴@56 zhedong=折懂@56 zheduan=这段@56 zhedui=这堆@56 zhefang=这房@56 zhefen=这分@56 " +
        "zhefu=这幅@56 zhegen=这根@56 zhehe=这盒@56 zhehui=这回@56 zhejian=这件@56 zhejiao=这角@56 zhejie=这节@56 " +
        "zhejin=这斤@56 zheju=这局@56 zheke=这克@56 zheke=这课@56 zheke=这颗@56 zhekuai=这块@56 zheli=这粒@56 zhemen=这门@56 " +
        "zhemi=这米@56 zhemiao=这秒@56 zhendong=振懂@56 zhenian=这年@56 zhenzhe=振着@56 zhenzou=振走@56 zhepan=这盘@56 " +
        "zhepi=这批@56 zhepian=这片@56 zhepian=这篇@56 zheping=这瓶@56 zhequn=这群@56 zheshan=这扇@56 zhesheng=这升@56 " +
        "zheshou=这首@56 zheshu=这书@56 zhesui=这岁@56 zhetai=这台@56 zhetao=这套@56 zheti=这题@56 zhetian=这天@56 " +
        "zhetiao=这条@56 zhetuan=这团@56 zhewan=这碗@56 zhewen=这问@56 zheye=这页@56 zheyi=这椅@56 zheyuan=这元@56 " +
        "zheyue=这月@56 zhezhang=这张@56 zhezhang=这章@56 zhezhe=折着@56 zhezheng=这帧@56 zhezhi=这支@56 zhezhi=这枝@56 " +
        "zhezhou=这周@56 zhezhuo=这桌@56 zhezou=折走@56 zhuadong=抓懂@56 zhuandong=转懂@56 zhuangdong=撞懂@56 " +
        "zhuangzhe=撞着@56 zhuangzou=撞走@56 zhuanzhe=转着@56 zhuanzou=转走@56",
        "zhuazhe=抓着@56 zhuazou=抓走@56 zoudong=走懂@56 zouzhe=走着@56 zouzou=走走@56 zuandong=钻懂@56 zuanzhe=钻着@56 " +
        "zuanzou=钻走@56 zuodong=做懂@56 zuodong=坐懂@56 zuodong=左懂@56 zuozhe=做着@56 zuozhe=坐着@56 zuozhe=左着@56 " +
        "zuozou=做走@56 zuozou=坐走@56 zuozou=左走@56 anyixie=暗一些@56 bagongjin=八公斤@56 bagongli=八公里@56 " +
        "bahaomi=八毫米@56 bahaosheng=八毫升@56 baishanglai=摆上来@56 baixiaqu=摆下去@56 bakuaiqian=八块钱@56 " +
        "bamaoqian=八毛钱@56 bangshanglai=帮上来@56 bangshanglai=绑上来@56 bangxiaqu=帮下去@56 bangxiaqu=绑下去@56 " +
        "banshanglai=搬上来@56 banxiaqu=搬下去@56 baobaoxia=包包下@56 baoshanglai=包上来@56 baoshanglai=抱上来@56 " +
        "baoxiaqu=包下去@56 baoxiaqu=抱下去@56 baoyixie=薄一些@56 baqianmi=八千米@56 baxiaoshi=八小时@56 beishanglai=背上来@56 " +
        "beixiaqu=背下去@56 beizixia=被子下@56 bingxiangxia=冰箱下@56 cashanglai=擦上来@56 caxiaqu=擦下去@56 " +
        "changshanglai=唱上来@56 changxiaqu=唱下去@56 changyixie=长一些@56 chenshanglai=沉上来@56 chenxiaqu=沉下去@56 " +
        "chishanglai=吃上来@56 chixiaqu=吃下去@56 chuangdanxia=床单下@56 chuanshanglai=穿上来@56 chuanxiaqu=穿下去@56 " +
        "chuishanglai=锤上来@56 chuixiaqu=锤下去@56 chushanglai=出上来@56 chuxiaqu=出下去@56 cuoshanglai=搓上来@56 " +
        "cuoxiaqu=搓下去@56 cuyixie=粗一些@56 daishanglai=戴上来@56 daixiaqu=戴下去@56 dashanglai=打上来@56 " +
        "dashanglai=答上来@56 daxiaqu=打下去@56 daxiaqu=答下去@56 dayixie=大一些@56 dengshanglai=等上来@56 dengxiaqu=等下去@56 " +
        "dianchixia=电池下@56 diannaoxia=电脑下@56 dianshixia=电视下@56 dieshanglai=叠上来@56 diexiaqu=叠下去@56 " +
        "dingshanglai=钉上来@56 dingxiaqu=钉下去@56 diyixie=低一些@56 dongshanglai=动上来@56 dongxiaqu=动下去@56 " +
        "duanshanglai=端上来@56 duanxiaqu=端下去@56 duanyixie=短一些@56 duoyixie=多一些@56 dushanglai=读上来@56 " +
        "duxiaqu=读下去@56 ergongjin=二公斤@56 ergongli=二公里@56 erhaomi=二毫米@56 erhaosheng=二毫升@56 erjixia=耳机下@56 " +
        "erkuaiqian=二块钱@56 ermaoqian=二毛钱@56 erqianmi=二千米@56 erxiaoshi=二小时@56 fangshanglai=放上来@56 " +
        "fangxiaqu=放下去@56 fanhexia=饭盒下@56 fanshanglai=翻上来@56 fanxiaqu=翻下去@56 fushanglai=浮上来@56 fuxiaqu=浮下去@56 " +
        "ganyixie=干一些@56 gaoyixie=高一些@56 gegongjin=各公斤@56 gegongli=各公里@56 gehaomi=各毫米@56 gehaosheng=各毫升@56 " +
        "geishanglai=给上来@56 geixiaqu=给下去@56 gekuaiqian=各块钱@56 gemaoqian=各毛钱@56 geqianmi=各千米@56 " +
        "gexiaoshi=各小时@56 guashanglai=刮上来@56 guashanglai=挂上来@56 guaxiaqu=刮下去@56 guaxiaqu=挂下去@56 " +
        "gunshanglai=滚上来@56 gunxiaqu=滚下去@56 hanshanglai=喊上来@56 hanxiaqu=喊下去@56 haoyixie=好一些@56 " +
        "heshanglai=喝上来@56 hexiaqu=喝下去@56 houshanglai=后上来@56 houxiaqu=后下去@56 houyixie=厚一些@56 huaiyixie=坏一些@56 " +
        "huangshanglai=晃上来@56 huangxiaqu=晃下去@56 huashanglai=滑上来@56 huashanglai=画上来@56 huaxiaqu=滑下去@56 " +
        "huaxiaqu=画下去@56 jiandaoxia=剪刀下@56 jiangshanglai=降上来@56 jiangxiaqu=降下去@56 jianpanxia=键盘下@56 " +
        "jianshanglai=剪上来@56 jianxiaqu=剪下去@56 jiaoshanglai=叫上来@56 jiaoshanglai=教上来@56 jiaoxiaqu=叫下去@56 " +
        "jiaoxiaqu=教下去@56 jieshanglai=接上来@56 jieshanglai=解上来@56 jiexiaqu=接下去@56 jiexiaqu=解下去@56 " +
        "jigongjin=几公斤@56 jigongli=几公里@56 jihaomi=几毫米@56 jihaosheng=几毫升@56 jikuaiqian=几块钱@56 jimaoqian=几毛钱@56 " +
        "jingzixia=镜子下@56 jinshanglai=进上来@56 jinxiaqu=进下去@56 jiqianmi=几千米@56 jiugongjin=九公斤@56 " +
        "jiugongli=九公里@56 jiuhaomi=九毫米@56 jiuhaosheng=九毫升@56 jiukuaiqian=九块钱@56 jiumaoqian=九毛钱@56 " +
        "jiuqianmi=九千米@56 jiuxiaoshi=九小时@56 jiuyixie=旧一些@56 jixiaoshi=几小时@56 juanshanglai=卷上来@56 " +
        "juanxiaqu=卷下去@56 jushanglai=举上来@56 juxiaqu=举下去@56 kaishanglai=开上来@56 kaixiaqu=开下去@56 " +
        "kangshanglai=扛上来@56 kangxiaqu=扛下去@56 kanshanglai=看上来@56 kanshanglai=砍上来@56 kanxiaqu=看下去@56 " +
        "kanxiaqu=砍下去@56 kongdiaoxia=空调下@56 kuaiyixie=快一些@56 kuaizixia=筷子下@56 kuanyixie=宽一些@56 " +
        "kunshanglai=捆上来@56 kunxiaqu=捆下去@56 kushanglai=哭上来@56 kuxiaqu=哭下去@56 kuzixia=裤子下@56 " +
        "laishanglai=来上来@56 laixiaqu=来下去@56 laoyixie=老一些@56 lashanglai=拉上来@56 laxiaqu=拉下去@56 lengyixie=冷一些@56 " +
        "lianggongjin=两公斤@56 lianggongli=两公里@56 lianghaomi=两毫米@56 lianghaosheng=两毫升@56 liangkuaiqian=两块钱@56 " +
        "liangmaoqian=两毛钱@56 liangqianmi=两千米@56 liangxiaoshi=两小时@56 liangyixie=亮一些@56 liangyixie=凉一些@56 " +
        "lishanglai=里上来@56 liugongjin=六公斤@56 liugongli=六公里@56 liuhaomi=六毫米@56 liuhaosheng=六毫升@56 " +
        "liukuaiqian=六块钱@56 liumaoqian=六毛钱@56 liuqianmi=六千米@56 liuxiaoshi=六小时@56 lixiaqu=里下去@56 " +
        "luoshanglai=落上来@56 luoxiaqu=落下去@56 maishanglai=买上来@56 maishanglai=卖上来@56 maixiaqu=买下去@56 " +
        "maixiaqu=卖下去@56 mangyixie=忙一些@56 manyixie=慢一些@56 maojinxia=毛巾下@56 maozixia=帽子下@56 mashanglai=抹上来@56 " +
        "maxiaqu=抹下去@56 meigongjin=每公斤@56 meigongli=每公里@56 meihaomi=每毫米@56 meihaosheng=每毫升@56 " +
        "meikuaiqian=每块钱@56 meimaoqian=每毛钱@56 meiqianmi=每千米@56 meixiaoshi=每小时@56 mougongjin=某公斤@56 " +
        "mougongli=某公里@56 mouhaomi=某毫米@56 mouhaosheng=某毫升@56 moukuaiqian=某块钱@56 moumaoqian=某毛钱@56 " +
        "mouqianmi=某千米@56 mouxiaoshi=某小时@56 nagongjin=哪公斤@56 nagongjin=那公斤@56 nagongli=哪公里@56 nagongli=那公里@56 " +
        "nahaomi=哪毫米@56 nahaomi=那毫米@56 nahaosheng=哪毫升@56 nahaosheng=那毫升@56 nakuaiqian=哪块钱@56 " +
        "nakuaiqian=那块钱@56 namaoqian=哪毛钱@56 namaoqian=那毛钱@56 naqianmi=哪千米@56 naqianmi=那千米@56 " +
        "nashanglai=拿上来@56 naxiaoshi=哪小时@56 naxiaoshi=那小时@56 naxiaqu=拿下去@56 nieshanglai=捏上来@56 " +
        "niexiaqu=捏下去@56 nuanyixie=暖一些@56 pangyixie=胖一些@56 panzixia=盘子下@56 paoshanglai=抛上来@56 " +
        "paoshanglai=跑上来@56 paoxiaqu=抛下去@56 paoxiaqu=跑下去@56 pashanglai=爬上来@56 paxiaqu=爬下去@56 " +
        "pengshanglai=捧上来@56 pengshanglai=碰上来@56 pengxiaqu=捧下去@56 pengxiaqu=碰下去@56 piaoshanglai=漂上来@56 " +
        "piaoxiaqu=漂下去@56 pingbanxia=平板下@56 pingmuxia=屏幕下@56 pishanglai=劈上来@56 pixiaqu=劈下去@56 " +
        "qianbaoxia=钱包下@56 qiangyixie=强一些@56 qianshanglai=前上来@56 qianxiaqu=前下去@56 qiaoshanglai=敲上来@56 " +
        "qiaoxiaqu=敲下去@56 qigongjin=七公斤@56 qigongli=七公里@56 qihaomi=七毫米@56 qihaosheng=七毫升@56 qikuaiqian=七块钱@56 " +
        "qimaoqian=七毛钱@56 qingshanglai=请上来@56 qingxiaqu=请下去@56 qiqianmi=七千米@56 qishanglai=起上来@56 " +
        "qixiaoshi=七小时@56 qixiaqu=起下去@56 qushanglai=去上来@56 quxiaqu=去下去@56 rangshanglai=让上来@56 " +
        "rangxiaqu=让下去@56 rengshanglai=扔上来@56 rengxiaqu=扔下去@56 reyixie=热一些@56 roushanglai=揉上来@56 " +
        "rouxiaqu=揉下去@56 ruanyixie=软一些@56 ruoyixie=弱一些@56 sangongjin=三公斤@56 sangongli=三公里@56 sanhaomi=三毫米@56 " +
        "sanhaosheng=三毫升@56 sankuaiqian=三块钱@56 sanmaoqian=三毛钱@56 sanqianmi=三千米@56 sanxiaoshi=三小时@56 " +
        "shangshanglai=上上来@56 shangxiaqu=上下去@56 shaoyixie=少一些@56 shaozixia=勺子下@56 shengshanglai=升上来@56 " +
        "shengxiaqu=升下去@56 shigongjin=十公斤@56 shigongli=十公里@56 shihaomi=十毫米@56 shihaosheng=十毫升@56 " +
        "shikuaiqian=十块钱@56 shimaoqian=十毛钱@56 shiqianmi=十千米@56 shixiaoshi=十小时@56 shiyixie=湿一些@56 " +
        "shoubiaoxia=手表下@56 shouhuanxia=手环下@56 shoujixia=手机下@56 shoutaoxia=手套下@56 shouyixie=瘦一些@56 " +
        "shuashanglai=刷上来@56 shuaxiaqu=刷下去@56 shubiaoxia=鼠标下@56 shuibeixia=水杯下@56 shuishanglai=睡上来@56 " +
        "shuixiaqu=睡下去@56 shuoshanglai=说上来@56 shuoxiaqu=说下去@56 shuzixia=梳子下@56 sigongjin=四公斤@56 " +
        "sigongli=四公里@56 sihaomi=四毫米@56 sihaosheng=四毫升@56 sikuaiqian=四块钱@56 simaoqian=四毛钱@56 siqianmi=四千米@56 " +
        "sishanglai=撕上来@56 sixiaoshi=四小时@56 sixiaqu=撕下去@56 songshanglai=送上来@56 songxiaqu=送下去@56 " +
        "suoshanglai=锁上来@56 suoxiaqu=锁下去@56 taishanglai=抬上来@56 taixiaqu=抬下去@56 tangshanglai=躺上来@56 " +
        "tangxiaqu=躺下去@56 tashanglai=踏上来@56 taxiaqu=踏下去@56 tiaoshanglai=挑上来@56 tiaoshanglai=跳上来@56 " +
        "tiaoxiaqu=挑下去@56 tiaoxiaqu=跳下去@56 tiemoxia=贴膜下@56 tieshanglai=贴上来@56 tiexiaqu=贴下去@56 " +
        "tingshanglai=听上来@56 tingxiaqu=听下去@56 tishanglai=提上来@56 tishanglai=踢上来@56 tixiaqu=提下去@56 " +
        "tixiaqu=踢下去@56 tuishanglai=推上来@56 tuixiaqu=推下去@56 tuoshanglai=托上来@56 tuoshanglai=脱上来@56 " +
        "tuoxiaqu=托下去@56 tuoxiaqu=脱下去@56 waishanglai=外上来@56 waixiaqu=外下去@56 wanshanglai=玩上来@56 " +
        "wanxiaqu=玩下去@56 wanyixie=晚一些@56 wazixia=袜子下@56 weijinxia=围巾下@56 wenshanglai=问上来@56 wenxiaqu=问下去@56 " +
        "woshanglai=握上来@56 woxiaqu=握下去@56 wugongjin=五公斤@56 wugongli=五公里@56 wuhaomi=五毫米@56 wuhaosheng=五毫升@56 " +
        "wukuaiqian=五块钱@56 wumaoqian=五毛钱@56 wuqianmi=五千米@56 wuxiaoshi=五小时@56 xiangjixia=相机下@56 " +
        "xiangshanglai=想上来@56 xiangxiaqu=想下去@56 xianyixie=闲一些@56 xiaoshanglai=笑上来@56 xiaoxiaqu=笑下去@56 " +
        "xiaoyixie=小一些@56 xiashanglai=下上来@56 xiaxiaqu=下下去@56 xieshanglai=写上来@56 xiexiaqu=写下去@56 " +
        "xiezixia=鞋子下@56 xingshanglai=醒上来@56 xingxiaqu=醒下去@56 xinyixie=新一些@56 xishanglai=洗上来@56 " +
        "xishanglai=系上来@56 xixiaqu=洗下去@56 xixiaqu=系下去@56 xiyixie=细一些@56 xuanshanglai=旋上来@56 xuanxiaqu=旋下去@56 " +
        "xueshanglai=削上来@56 xueshanglai=学上来@56 xuexiaqu=削下去@56 xuexiaqu=学下去@56 yanjingxia=眼镜下@56 " +
        "yaoshanglai=摇上来@56 yaoxiaqu=摇下去@56 yashuaxia=牙刷下@56 yifuxia=衣服下@56 yigongjin=一公斤@56 yigongli=一公里@56 " +
        "yihaomi=一毫米@56 yihaosheng=一毫升@56 yikuaiqian=一块钱@56 yimaoqian=一毛钱@56 yingyixie=硬一些@56 " +
        "yinxiangxia=音箱下@56 yiqianmi=一千米@56 yishanglai=移上来@56",
        "yixiaoshi=一小时@56 yixiaqu=移下去@56 youshanglai=右上来@56 youxiaqu=右下去@56 yueshanglai=跃上来@56 " +
        "yuexiaqu=跃下去@56 yusanxia=雨伞下@56 zaoyixie=早一些@56 zashanglai=砸上来@56 zaxiaqu=砸下去@56 zhaishanglai=摘上来@56 " +
        "zhaixiaqu=摘下去@56 zhaiyixie=窄一些@56 zhanshanglai=站上来@56 zhanxiaqu=站下去@56 zhaoshanglai=找上来@56 " +
        "zhaoxiaqu=找下去@56 zhegongjin=这公斤@56 zhegongli=这公里@56 zhehaomi=这毫米@56 zhehaosheng=这毫升@56 " +
        "zhekuaiqian=这块钱@56 zhemaoqian=这毛钱@56 zhenshanglai=振上来@56 zhenxiaqu=振下去@56 zheqianmi=这千米@56 " +
        "zheshanglai=折上来@56 zhexiaoshi=这小时@56 zhexiaqu=折下去@56 zhijiaxia=支架下@56 zhuangshanglai=撞上来@56 " +
        "zhuangxiaqu=撞下去@56 zhuanshanglai=转上来@56 zhuanxiaqu=转下去@56 zhuashanglai=抓上来@56 zhuaxiaqu=抓下去@56 " +
        "zoushanglai=走上来@56 zouxiaqu=走下去@56 zuanshanglai=钻上来@56 zuanxiaqu=钻下去@56 zuoshanglai=做上来@56 " +
        "zuoshanglai=坐上来@56 zuoshanglai=左上来@56 zuoxiaqu=做下去@56 zuoxiaqu=坐下去@56 zuoxiaqu=左下去@56 " +
        "baohukexia=保护壳下@56 bijibenxia=笔记本下@56 chongdianqixia=充电器下@56 dayinjixia=打印机下@56 " +
        "dianfanbaoxia=电饭煲下@56 dianfengshanxia=电风扇下@56 ganghuamoxia=钢化膜下@56 jiashiqixia=加湿器下@56 " +
        "jinghuaqixia=净化器下@56 luyouqixia=路由器下@56 reshuiqixia=热水器下@56 saodijixia=扫地机下@56 shujuxianxia=数据线下@56 " +
        "weiboluxia=微波炉下@56 xianshiqixia=显示器下@56 xiyijixia=洗衣机下@56 bingren=病人@55 bobo=伯伯@55 chushi=厨师@55 " +
        "gugu=姑姑@55 hushi=护士@55 jingcha=警察@55 jiujiu=舅舅@55 xiaozhang=校长@55 yima=姨妈@55 hukouben=户口本@55 " +
        "jiehunzheng=结婚证@55 baidiao=摆掉@54 baizhu=摆住@54 bandiao=搬掉@54 bangdiao=帮掉@54 bangdiao=绑掉@54 " +
        "bangzhu=帮住@54 bangzhu=绑住@54 banzhu=搬住@54 baodiao=包掉@54 baodiao=抱掉@54 baozhu=包住@54 baozhu=抱住@54 " +
        "beidiao=背掉@54 beizhu=背住@54 bendi=本地@54 cadiao=擦掉@54 cazhu=擦住@54 chaguan=茶馆@54 changdiao=唱掉@54 " +
        "changzhu=唱住@54 chendiao=沉掉@54 chengshi=城市@54 chenzhu=沉住@54 chidiao=吃掉@54 chizhu=吃住@54 " +
        "chuandiao=穿掉@54 chuanzhu=穿住@54 chudiao=出掉@54 chuidiao=锤掉@54 chuizhu=锤住@54 chuzhu=出住@54 cunli=村里@54 " +
        "cuodiao=搓掉@54 cuozhu=搓住@54 dadiao=打掉@54 dadiao=答掉@54 daidiao=戴掉@54 daizhu=戴住@54 daohou=刀后@54 " +
        "daoqian=刀前@54 daozhong=刀中@54 dazhu=打住@54 dazhu=答住@54 dengdiao=等掉@54 dengzhu=等住@54 diediao=叠掉@54 " +
        "diezhu=叠住@54 dingdiao=钉掉@54 dingzhu=钉住@54 dongdiao=动掉@54 dongzhu=动住@54 duandiao=端掉@54 duanzhu=端住@54 " +
        "dudiao=读掉@54 duzhu=读住@54 ertong=儿童@54 fandian=饭店@54 fandiao=翻掉@54 fangdiao=放掉@54 fangzhu=放住@54 " +
        "fanzhu=翻住@54 fudiao=浮掉@54 fuqi=夫妻@54 fuzhu=浮住@54 geidiao=给掉@54 geizhu=给住@54 gongchang=工厂@54 " +
        "guadiao=刮掉@54 guadiao=挂掉@54 guazhu=刮住@54 guazhu=挂住@54 gundiao=滚掉@54 gunzhu=滚住@54 guohou=锅后@54 " +
        "guonei=国内@54 guoqian=锅前@54 guowai=国外@54 guozhong=锅中@54 handiao=喊掉@54 hanzhu=喊住@54 hediao=喝掉@54 " +
        "hezhu=喝住@54 houdai=后代@54 houdiao=后掉@54 houzhu=后住@54 huadiao=滑掉@54 huadiao=画掉@54 huangdiao=晃掉@54 " +
        "huangzhu=晃住@54 huazhu=滑住@54 huazhu=画住@54 jiali=家里@54 jiandiao=剪掉@54 jiangdiao=降掉@54 jiangzhu=降住@54 " +
        "jianzhu=剪住@54 jiaodiao=叫掉@54 jiaodiao=教掉@54 jiaozhu=叫住@54 jiaozhu=教住@54 jiaren=家人@54 jiaxiang=家乡@54 " +
        "jiediao=接掉@54 jiediao=解掉@54 jiezhu=接住@54 jiezhu=解住@54 jindiao=进掉@54 jinzhu=进住@54 juandiao=卷掉@54 " +
        "juanzhu=卷住@54 judiao=举掉@54 juzhu=举住@54 kaidiao=开掉@54 kaizhu=开住@54 kandiao=看掉@54 kandiao=砍掉@54 " +
        "kangdiao=扛掉@54 kangzhu=扛住@54 kanzhu=看住@54 kanzhu=砍住@54 kudiao=哭掉@54 kundiao=捆掉@54 kunzhu=捆住@54 " +
        "kuzhu=哭住@54 ladiao=拉掉@54 laidiao=来掉@54 laizhu=来住@54 laojia=老家@54 laonian=老年@54 laoren=老人@54 " +
        "lazhu=拉住@54 lidiao=里掉@54 lizhu=里住@54 luodiao=落掉@54 luozhu=落住@54 madiao=抹掉@54 maidiao=买掉@54 " +
        "maidiao=卖掉@54 maizhu=买住@54 maizhu=卖住@54 mazhu=抹住@54 nadiao=拿掉@54 nanren=男人@54 nansheng=男生@54 " +
        "nazhu=拿住@54 niediao=捏掉@54 niezhu=捏住@54 nongcun=农村@54 nvren=女人@54 nvsheng=女生@54 padiao=爬掉@54 " +
        "paodiao=抛掉@54 paodiao=跑掉@54 paozhu=抛住@54 paozhu=跑住@54 pazhu=爬住@54 pengdiao=捧掉@54 pengdiao=碰掉@54 " +
        "pengzhu=捧住@54 pengzhu=碰住@54 piaodiao=漂掉@54 piaozhu=漂住@54 pidiao=劈掉@54 pizhu=劈住@54 qiandiao=前掉@54 " +
        "qianzhu=前住@54 qiaodiao=敲掉@54 qiaozhu=敲住@54 qidiao=起掉@54 qingdiao=请掉@54 qingnian=青年@54 qingzhu=请住@54 " +
        "qinqi=亲戚@54 qizhu=起住@54 quanguo=全国@54 quansheng=全省@54 quanshi=全市@54 qudiao=去掉@54 qunzhong=群众@54 " +
        "quzhu=去住@54 rangdiao=让掉@54 rangzhu=让住@54 rengdiao=扔掉@54 rengzhu=扔住@54 roudiao=揉掉@54 rouzhu=揉住@54 " +
        "shangdiao=上掉@54 shangzhu=上住@54 shengdiao=升掉@54 shengli=省里@54 shengzhu=升住@54 shijie=世界@54 shili=市里@54 " +
        "shuadiao=刷掉@54 shuazhu=刷住@54 shudian=书店@54 shuidiao=睡掉@54 shuizhu=睡住@54 shuodiao=说掉@54 shuozhu=说住@54 " +
        "sidiao=撕掉@54 sizhu=撕住@54 songdiao=送掉@54 songzhu=送住@54 suodiao=锁掉@54 suozhu=锁住@54 tadiao=踏掉@54 " +
        "taidiao=抬掉@54 taizhu=抬住@54 tangdiao=躺掉@54 tangzhu=躺住@54 tazhu=踏住@54 tiaodiao=挑掉@54 tiaodiao=跳掉@54 " +
        "tiaozhu=挑住@54 tiaozhu=跳住@54 tidiao=提掉@54 tidiao=踢掉@54 tiediao=贴掉@54 tiezhu=贴住@54 tingdiao=听掉@54 " +
        "tingzhu=听住@54 tizhu=提住@54 tizhu=踢住@54 tuidiao=推掉@54 tuizhu=推住@54 tuodiao=托掉@54 tuodiao=脱掉@54 " +
        "tuozhu=托住@54 tuozhu=脱住@54 waidi=外地@54 waidiao=外掉@54 waizhu=外住@54 wandiao=玩掉@54 wanhou=碗后@54 " +
        "wanqian=碗前@54 wanzhong=碗中@54 wanzhu=玩住@54 wendiao=问掉@54 wenzhu=问住@54 wodiao=握掉@54 wozhu=握住@54 " +
        "xiadiao=下掉@54 xiangdiao=想掉@54 xiangzhu=想住@54 xianli=县里@54 xiaodiao=笑掉@54 xiaozhu=笑住@54 xiazhu=下住@54 " +
        "xidiao=洗掉@54 xidiao=系掉@54 xiediao=写掉@54 xiezhu=写住@54 xingdiao=醒掉@54 xingzhu=醒住@54 xizhu=洗住@54 " +
        "xizhu=系住@54 xuandiao=旋掉@54 xuanzhu=旋住@54 xuediao=削掉@54 xuediao=学掉@54 xuezhu=削住@54 xuezhu=学住@54 " +
        "yaodian=药店@54 yaodiao=摇掉@54 yaozhu=摇住@54 yidiao=移掉@54 ying=婴儿@54 yizhu=移住@54 youdiao=右掉@54 " +
        "youju=邮局@54 youzhu=右住@54 yuediao=跃掉@54 yuezhu=跃住@54 zadiao=砸掉@54 zazhu=砸住@54 zhaidiao=摘掉@54 " +
        "zhaizhu=摘住@54 zhandiao=站掉@54 zhanzhu=站住@54 zhaodiao=找掉@54 zhaozhu=找住@54 zhediao=折掉@54 zhendiao=振掉@54 " +
        "zhenshang=镇上@54 zhenzhu=振住@54 zhezhu=折住@54 zhongnian=中年@54 zhuadiao=抓掉@54 zhuandiao=转掉@54 " +
        "zhuangdiao=撞掉@54 zhuangzhu=撞住@54 zhuanzhu=转住@54 zhuazhu=抓住@54 zinv=子女@54 zoudiao=走掉@54 zouzhu=走住@54 " +
        "zuandiao=钻掉@54 zuanzhu=钻住@54 zuodiao=做掉@54 zuodiao=坐掉@54 zuodiao=左掉@54 zuozhu=做住@54 zuozhu=坐住@54 " +
        "zuozhu=左住@54 zuxian=祖先@54 anhenduo=暗很多@54 baobaohou=包包后@54 baobaoqian=包包前@54 baobaozhong=包包中@54 " +
        "baohenduo=薄很多@54 beizihou=被子后@54 beiziqian=被子前@54 beizizhong=被子中@54 bingxianghou=冰箱后@54 " +
        "bingxiangqian=冰箱前@54 bingxiangzhong=冰箱中@54 changhenduo=长很多@54 chuangdanhou=床单后@54 " +
        "chuangdanqian=床单前@54 chuangdanzhong=床单中@54 cuhenduo=粗很多@54 dahenduo=大很多@54 dianchihou=电池后@54 " +
        "dianchiqian=电池前@54 dianchizhong=电池中@54 diannaohou=电脑后@54 diannaoqian=电脑前@54 diannaozhong=电脑中@54 " +
        "dianshihou=电视后@54 dianshiqian=电视前@54 dianshizhong=电视中@54 dihenduo=低很多@54 duanhenduo=短很多@54 " +
        "duohenduo=多很多@54 erjihou=耳机后@54 erjiqian=耳机前@54 erjizhong=耳机中@54 fanhehou=饭盒后@54 fanheqian=饭盒前@54 " +
        "fanhezhong=饭盒中@54 fuzhuangdian=服装店@54 ganhenduo=干很多@54 gaohenduo=高很多@54 haohenduo=好很多@54 " +
        "houhenduo=厚很多@54 huaihenduo=坏很多@54 jiandaohou=剪刀后@54 jiandaoqian=剪刀前@54 jiandaozhong=剪刀中@54 " +
        "jianpanhou=键盘后@54 jianpanqian=键盘前@54 jianpanzhong=键盘中@54 jingzihou=镜子后@54 jingziqian=镜子前@54 " +
        "jingzizhong=镜子中@54 jiuhenduo=旧很多@54 kafeiguan=咖啡馆@54 kongdiaohou=空调后@54 kongdiaoqian=空调前@54 " +
        "kongdiaozhong=空调中@54 kuaihenduo=快很多@54 kuaizihou=筷子后@54 kuaiziqian=筷子前@54 kuaizizhong=筷子中@54 " +
        "kuanhenduo=宽很多@54 kuzihou=裤子后@54 kuziqian=裤子前@54 kuzizhong=裤子中@54 laohenduo=老很多@54 lenghenduo=冷很多@54 " +
        "lianghenduo=亮很多@54 lianghenduo=凉很多@54 lifadian=理发店@54 manghenduo=忙很多@54 manhenduo=慢很多@54 " +
        "maojinhou=毛巾后@54",
        "maojinqian=毛巾前@54 maojinzhong=毛巾中@54 maozihou=帽子后@54 maoziqian=帽子前@54 maozizhong=帽子中@54 " +
        "nianqingren=年轻人@54 nuanhenduo=暖很多@54 panghenduo=胖很多@54 panzihou=盘子后@54 panziqian=盘子前@54 " +
        "panzizhong=盘子中@54 pingbanhou=平板后@54 pingbanqian=平板前@54 pingbanzhong=平板中@54 pingmuhou=屏幕后@54 " +
        "pingmuqian=屏幕前@54 pingmuzhong=屏幕中@54 qianbaohou=钱包后@54 qianbaoqian=钱包前@54 qianbaozhong=钱包中@54 " +
        "qianghenduo=强很多@54 rehenduo=热很多@54 ruanhenduo=软很多@54 ruohenduo=弱很多@54 shaohenduo=少很多@54 " +
        "shaozihou=勺子后@54 shaoziqian=勺子前@54 shaozizhong=勺子中@54 shihenduo=湿很多@54 shoubiaohou=手表后@54 " +
        "shoubiaoqian=手表前@54 shoubiaozhong=手表中@54 shouhenduo=瘦很多@54 shouhuanhou=手环后@54 shouhuanqian=手环前@54 " +
        "shouhuanzhong=手环中@54 shoujidian=手机店@54 shoujihou=手机后@54 shoujiqian=手机前@54 shoujizhong=手机中@54 " +
        "shoutaohou=手套后@54 shoutaoqian=手套前@54 shoutaozhong=手套中@54 shubiaohou=鼠标后@54 shubiaoqian=鼠标前@54 " +
        "shubiaozhong=鼠标中@54 shuibeihou=水杯后@54 shuibeiqian=水杯前@54 shuibeizhong=水杯中@54 shuzihou=梳子后@54 " +
        "shuziqian=梳子前@54 shuzizhong=梳子中@54 tiemohou=贴膜后@54 tiemoqian=贴膜前@54 tiemozhong=贴膜中@54 " +
        "wanhenduo=晚很多@54 wazihou=袜子后@54 waziqian=袜子前@54 wazizhong=袜子中@54 weijinhou=围巾后@54 weijinqian=围巾前@54 " +
        "weijinzhong=围巾中@54 xiangjihou=相机后@54 xiangjiqian=相机前@54 xiangjizhong=相机中@54 xianhenduo=闲很多@54 " +
        "xiaoguniang=小姑娘@54 xiaohenduo=小很多@54 xiaohuozi=小伙子@54 xiezihou=鞋子后@54 xieziqian=鞋子前@54 " +
        "xiezizhong=鞋子中@54 xihenduo=细很多@54 xinhenduo=新很多@54 yanjinghou=眼镜后@54 yanjingqian=眼镜前@54 " +
        "yanjingzhong=眼镜中@54 yashuahou=牙刷后@54 yashuaqian=牙刷前@54 yashuazhong=牙刷中@54 yifuhou=衣服后@54 " +
        "yifuqian=衣服前@54 yifuzhong=衣服中@54 yinghenduo=硬很多@54 yinxianghou=音箱后@54 yinxiangqian=音箱前@54 " +
        "yinxiangzhong=音箱中@54 yusanhou=雨伞后@54 yusanqian=雨伞前@54 yusanzhong=雨伞中@54 zaohenduo=早很多@54 " +
        "zhaihenduo=窄很多@54 zhijiahou=支架后@54 zhijiaqian=支架前@54 zhijiazhong=支架中@54 zhuanmaidian=专卖店@54 " +
        "baohukehou=保护壳后@54 baohukeqian=保护壳前@54 baohukezhong=保护壳中@54 bijibenhou=笔记本后@54 bijibenqian=笔记本前@54 " +
        "bijibenzhong=笔记本中@54 chongdianqihou=充电器后@54 chongdianqiqian=充电器前@54 chongdianqizhong=充电器中@54 " +
        "dayinjihou=打印机后@54 dayinjiqian=打印机前@54 dayinjizhong=打印机中@54 dianfanbaohou=电饭煲后@54 " +
        "dianfanbaoqian=电饭煲前@54 dianfanbaozhong=电饭煲中@54 dianfengshanhou=电风扇后@54 dianfengshanqian=电风扇前@54 " +
        "dianfengshanzhong=电风扇中@54 ganghuamohou=钢化膜后@54 ganghuamoqian=钢化膜前@54 ganghuamozhong=钢化膜中@54 " +
        "jiashiqihou=加湿器后@54 jiashiqiqian=加湿器前@54 jiashiqizhong=加湿器中@54 jinghuaqihou=净化器后@54 " +
        "jinghuaqiqian=净化器前@54 jinghuaqizhong=净化器中@54 luyouqihou=路由器后@54 luyouqiqian=路由器前@54 " +
        "luyouqizhong=路由器中@54 reshuiqihou=热水器后@54 reshuiqiqian=热水器前@54 reshuiqizhong=热水器中@54 " +
        "saodijihou=扫地机后@54 saodijiqian=扫地机前@54 saodijizhong=扫地机中@54 shujuxianhou=数据线后@54 " +
        "shujuxianqian=数据线前@54 shujuxianzhong=数据线中@54 weiboluhou=微波炉后@54 weiboluqian=微波炉前@54 " +
        "weiboluzhong=微波炉中@54 xianshiqihou=显示器后@54 xianshiqiqian=显示器前@54 xianshiqizhong=显示器中@54 " +
        "xiyijihou=洗衣机后@54 xiyijiqian=洗衣机前@54 xiyijizhong=洗衣机中@54 baitian=白天@53 bangwan=傍晚@53 banye=半夜@53 " +
        "caochang=操场@53 fancai=饭菜@53 fanwan=饭碗@53 fanzhuo=饭桌@53 gongyuan=公园@53 guangchang=广场@53 haibian=海边@53 " +
        "hebian=河边@53 huanghun=黄昏@53 jiaoshi=教室@53 jiedao=街道@53 kuaizi=筷子@53 malu=马路@53 menkou=门口@53 " +
        "panzi=盘子@53 qiaobian=桥边@53 qingchen=清晨@53 shanshang=山上@53 shanxia=山下@53 shaozi=勺子@53 shenye=深夜@53 " +
        "shitang=食堂@53 sushe=宿舍@53 wancan=晚餐@53 wucan=午餐@53 wuli=屋里@53 wushui=午睡@53 wuwai=屋外@53 wuxiu=午休@53 " +
        "xiujia=休假@53 yuanzi=院子@53 zaocan=早餐@53 bangongshi=办公室@53 banshichu=办事处@53 huiyishi=会议室@53 " +
        "qijiandian=旗舰店@53 shiyanshi=实验室@53 tiyandian=体验店@53 tiyuguan=体育馆@53 tushuguan=图书馆@53 xingqiri=星期日@53 " +
        "youyongchi=游泳池@53 yuanzili=院子里@53 baobiao=报表@52 biaoge=表格@52 canshu=参数@52 changdu=长度@52 chicun=尺寸@52 " +
        "dangan=档案@52 daobian=刀边@52 daomian=刀面@52 daowai=刀外@52 daxiao=大小@52 dianli=店里@52 fuli=福利@52 " +
        "gaodu=高度@52 guige=规格@52 guobian=锅边@52 guomian=锅面@52 guowai=锅外@52 houdu=厚度@52 jilu=记录@52 kuandu=宽度@52 " +
        "luxiang=录像@52 luyin=录音@52 qunli=群里@52 qunliao=群聊@52 siliao=私聊@52 wanbian=碗边@52 wanmian=碗面@52 " +
        "wanwai=碗外@52 xinghao=型号@52 zhengming=证明@52 zhongliang=重量@52 baobaobian=包包边@52 baobaomian=包包面@52 " +
        "baobaowai=包包外@52 beizibian=被子边@52 beizimian=被子面@52 beiziwai=被子外@52 bingxiangbian=冰箱边@52 " +
        "bingxiangmian=冰箱面@52 bingxiangwai=冰箱外@52 caishichang=菜市场@52 chaoshili=超市里@52 chuangdanbian=床单边@52 " +
        "chuangdanmian=床单面@52 chuangdanwai=床单外@52 dayinji=打印机@52 dianchibian=电池边@52 dianchimian=电池面@52 " +
        "dianchiwai=电池外@52 dianfengshan=电风扇@52 diannaobian=电脑边@52 diannaomian=电脑面@52 diannaowai=电脑外@52 " +
        "dianshibian=电视边@52 dianshiji=电视机@52 dianshimian=电视面@52 dianshiwai=电视外@52 duanshipin=短视频@52 " +
        "erjibian=耳机边@52 erjimian=耳机面@52 erjiwai=耳机外@52 fanhebian=饭盒边@52 fanhemian=饭盒面@52 fanhewai=饭盒外@52 " +
        "fuyinji=复印机@52 jiandaobian=剪刀边@52 jiandaomian=剪刀面@52 jiandaowai=剪刀外@52 jianpanbian=键盘边@52 " +
        "jianpanmian=键盘面@52 jianpanwai=键盘外@52 jiashiqi=加湿器@52 jingzibian=镜子边@52 jingzimian=镜子面@52 " +
        "jingziwai=镜子外@52 kongdiaobian=空调边@52 kongdiaomian=空调面@52 kongdiaowai=空调外@52 kuaizibian=筷子边@52 " +
        "kuaizimian=筷子面@52 kuaiziwai=筷子外@52 kuzibian=裤子边@52 kuzimian=裤子面@52 kuziwai=裤子外@52 maojinbian=毛巾边@52 " +
        "maojinmian=毛巾面@52 maojinwai=毛巾外@52 maozibian=帽子边@52 maozimian=帽子面@52 maoziwai=帽子外@52 " +
        "panzibian=盘子边@52 panzimian=盘子面@52 panziwai=盘子外@52 pingbanbian=平板边@52 pingbanmian=平板面@52 " +
        "pingbanwai=平板外@52 pingmubian=屏幕边@52 pingmumian=屏幕面@52 pingmuwai=屏幕外@52 qianbaobian=钱包边@52 " +
        "qianbaomian=钱包面@52 qianbaowai=钱包外@52 qunuanqi=取暖器@52 shangchangli=商场里@52 shaozibian=勺子边@52 " +
        "shaozimian=勺子面@52 shaoziwai=勺子外@52 shoubiaobian=手表边@52 shoubiaomian=手表面@52 shoubiaowai=手表外@52 " +
        "shouhuanbian=手环边@52 shouhuanmian=手环面@52 shouhuanwai=手环外@52 shoujibian=手机边@52 shoujimian=手机面@52 " +
        "shoujiwai=手机外@52 shoutaobian=手套边@52 shoutaomian=手套面@52 shoutaowai=手套外@52 shubiaobian=鼠标边@52 " +
        "shubiaomian=鼠标面@52 shubiaowai=鼠标外@52 shuibeibian=水杯边@52 shuibeimian=水杯面@52 shuibeiwai=水杯外@52 " +
        "shuzibian=梳子边@52 shuzimian=梳子面@52 shuziwai=梳子外@52 tiemobian=贴膜边@52 tiemomian=贴膜面@52 tiemowai=贴膜外@52 " +
        "wazibian=袜子边@52 wazimian=袜子面@52 waziwai=袜子外@52 weibolu=微波炉@52 weijinbian=围巾边@52 weijinmian=围巾面@52 " +
        "weijinwai=围巾外@52 weixinhao=微信号@52 xiangjibian=相机边@52 xiangjimian=相机面@52 xiangjiwai=相机外@52 " +
        "xiezibian=鞋子边@52 xiezimian=鞋子面@52 xieziwai=鞋子外@52 yanjingbian=眼镜边@52 yanjingmian=眼镜面@52 " +
        "yanjingwai=眼镜外@52 yashuabian=牙刷边@52 yashuamian=牙刷面@52 yashuawai=牙刷外@52 yifubian=衣服边@52 " +
        "yifumian=衣服面@52 yifuwai=衣服外@52 yinxiangbian=音箱边@52 yinxiangmian=音箱面@52 yinxiangwai=音箱外@52 " +
        "yusanbian=雨伞边@52 yusanmian=雨伞面@52 yusanwai=雨伞外@52 zhijiabian=支架边@52 zhijiamian=支架面@52 " +
        "zhijiawai=支架外@52 baohukebian=保护壳边@52 baohukemian=保护壳面@52 baohukewai=保护壳外@52 bijibenbian=笔记本边@52 " +
        "bijibenmian=笔记本面@52 bijibenwai=笔记本外@52 chongdianqibian=充电器边@52 chongdianqimian=充电器面@52 " +
        "chongdianqiwai=充电器外@52 dayinjibian=打印机边@52 dayinjimian=打印机面@52 dayinjiwai=打印机外@52 " +
        "dianfanbaobian=电饭煲边@52 dianfanbaomian=电饭煲面@52 dianfanbaowai=电饭煲外@52 dianfengshanbian=电风扇边@52 " +
        "dianfengshanmian=电风扇面@52 dianfengshanwai=电风扇外@52 dianhuahaoma=电话号码@52 ganghuamobian=钢化膜边@52 " +
        "ganghuamomian=钢化膜面@52 ganghuamowai=钢化膜外@52 jiashiqibian=加湿器边@52 jiashiqimian=加湿器面@52 " +
        "jiashiqiwai=加湿器外@52 jinghuaqibian=净化器边@52 jinghuaqimian=净化器面@52 jinghuaqiwai=净化器外@52 " +
        "luyouqibian=路由器边@52 luyouqimian=路由器面@52 luyouqiwai=路由器外@52 pengyouquanli=朋友圈里@52 " +
        "reshuiqibian=热水器边@52 reshuiqimian=热水器面@52 reshuiqiwai=热水器外@52 saodijibian=扫地机边@52 " +
        "saodijimian=扫地机面@52 saodijiwai=扫地机外@52 shoujihaoma=手机号码@52 shujuxianbian=数据线边@52 " +
        "shujuxianmian=数据线面@52 shujuxianwai=数据线外@52 taishidiannao=台式电脑@52 weibolubian=微波炉边@52 " +
        "weibolumian=微波炉面@52 weiboluwai=微波炉外@52 xianshiqibian=显示器边@52 xianshiqimian=显示器面@52 " +
        "xianshiqiwai=显示器外@52 xiyijibian=洗衣机边@52 xiyijimian=洗衣机面@52 xiyijiwai=洗衣机外@52 zhanghaomima=账号密码@52 " +
        "beidou=北斗@51 caisi=蔡司@51 chuanyin=传音@51 dajiang=大疆@51 duanwang=断网@51 fuka=副卡@51 gaoshua=高刷@51 " +
        "gaotong=高通@51 guangxian=光纤@51 hasu=哈苏@51 heisha=黑鲨@51 hongmo=红魔@51 jianeng=佳能@51 laika=徕卡@51 " +
        "lianwang=联网@51 meizu=魅族@51 miaobiao=秒表@51 naozhong=闹钟@51 neiping=内屏@51 nikang=尼康@51 qilin=麒麟@51 " +
        "rili=日历@51 seyu=色域@51 shangwang=上网@51 shizhong=时钟@51 suoni=索尼@51 tianji=天玑@51 waiping=外屏@51 " +
        "wangsu=网速@51 xianka=显卡@51 xiaolong=骁龙@51 yingpan=硬盘@51 yingshi=影石@51 youpan=优盘@51 zhendong=振动@51 " +
        "zhenwo=真我@51 zhiping=直屏@51 zhuban=主板@51 zhuka=主卡@51 beiwanglu=备忘录@51 cunchuka=存储卡@51 " +
        "dianhuaka=电话卡@51 duanbaowen=短报文@51 duibidu=对比度@51",
        "jishiben=记事本@51 jishiqi=计时器@51 jisuanqi=计算器@51 lianfake=联发科@51 liuliangka=流量卡@51 luyinji=录音机@51 " +
        "meixinhao=没信号@51 neicunka=内存卡@51 neicuntiao=内存条@51 nubiya=努比亚@51 nuojiya=诺基亚@51 quanwangtong=全网通@51 " +
        "qumianping=曲面屏@51 shoudiantong=手电筒@51 wulianka=物联卡@51 xinhaoqiang=信号强@51 xinhaoruo=信号弱@51 " +
        "yingteer=英特尔@51 yingweida=英伟达@51 zhinanzhen=指南针@51 cebianzhiwen=侧边指纹@51 chaojishengdian=超级省电@51 " +
        "feixingmoshi=飞行模式@51 gekongshoushi=隔空手势@51 gutaiyingpan=固态硬盘@51 jingyinmoshi=静音模式@51 " +
        "jixieyingpan=机械硬盘@51 junhengmoshi=均衡模式@51 kongqizhiliang=空气质量@51 mimajiesuo=密码解锁@51 " +
        "motuoluola=摩托罗拉@51 pingxiazhiwen=屏下指纹@51 renlianjiesuo=人脸解锁@51 rongyaoerji=荣耀耳机@51 " +
        "rongyaopingban=荣耀平板@51 rongyaoshoubiao=荣耀手表@51 shengdianmoshi=省电模式@51 shishouchukong=湿手触控@51 " +
        "shuangkashuangdai=双卡双待@51 shuangxiangweixing=双向卫星@51 tianqiyubao=天气预报@51 tuananjiesuo=图案解锁@51 " +
        "weixingtongxin=卫星通信@51 wujinengxiao=五级能效@51 wuraomoshi=勿扰模式@51 wuxianwangluo=无线网络@51 " +
        "xingnengmoshi=性能模式@51 xipingxianshi=息屏显示@51 yidongwangluo=移动网络@51 yidongyingpan=移动硬盘@51 " +
        "yijinengxiao=一级能效@51 yingjitongxin=应急通信@51 youximoshi=游戏模式@51 zhiwenjiesuo=指纹解锁@51 " +
        "chukongcaiyanglv=触控采样率@51 luyouqishezhi=路由器设置@51 quantianhouxianshi=全天候显示@51 rongyaobijiben=荣耀笔记本@51 " +
        "zishiyingshuaxinlv=自适应刷新率@51 bangong=办公@50 baozha=爆炸@50 bingbao=冰雹@50 daiji=待机@50 daonei=刀内@50 " +
        "daotou=刀头@50 daxue=大雪@50 dongtu=动图@50 duandian=断电@50 duanlu=短路@50 duoyun=多云@50 fangda=放大@50 " +
        "fanye=翻页@50 feiteng=沸腾@50 guonei=锅内@50 guotou=锅头@50 huancun=缓存@50 huatong=话筒@50 jiangzao=降噪@50 " +
        "jianji=剪辑@50 jiazai=加载@50 jiebing=结冰@50 jingxiang=镜像@50 kuozhan=扩展@50 laba=喇叭@50 laidian=来电@50 " +
        "liuchang=流畅@50 loudian=漏电@50 lvjing=滤镜@50 manchong=慢充@50 meiyan=美颜@50 niehe=捏合@50 ninggu=凝固@50 " +
        "ranshao=燃烧@50 ronghua=融化@50 shengdian=省电@50 shuangdong=霜冻@50 shuaxin=刷新@50 suoxiao=缩小@50 " +
        "texiao=特效@50 tiezhi=贴纸@50 tingdian=停电@50 tingtong=听筒@50 touping=投屏@50 tuodong=拖动@50 wannei=碗内@50 " +
        "wantou=碗头@50 xiaoxue=小雪@50 xiutu=修图@50 xuanzhuan=旋转@50 yinliang=音量@50 yinxiang=音响@50 yinxiao=音效@50 " +
        "yinzhi=音质@50 zhengfa=蒸发@50 anjile=暗极了@50 banruer=半入耳@50 baobaonei=包包内@50 baobaotou=包包头@50 " +
        "baojile=薄极了@50 beizinei=被子内@50 beizitou=被子头@50 biaoqingbao=表情包@50 bingxiangnei=冰箱内@50 " +
        "bingxiangtou=冰箱头@50 bitelv=比特率@50 caiyanglv=采样率@50 changjile=长极了@50 chongdiankou=充电口@50 " +
        "chongdiantou=充电头@50 chongdianxian=充电线@50 chuangdannei=床单内@50 chuangdantou=床单头@50 cujile=粗极了@50 " +
        "dajile=大极了@50 danshengdao=单声道@50 daofujin=刀附近@50 daohanglan=导航栏@50 dianchinei=电池内@50 " +
        "dianchitou=电池头@50 diannaonei=电脑内@50 diannaotou=电脑头@50 dianshinei=电视内@50 dianshitou=电视头@50 " +
        "dijile=低极了@50 diyinpao=低音炮@50 duanjile=短极了@50 duojile=多极了@50 erjikong=耳机孔@50 erjinei=耳机内@50 " +
        "erjitou=耳机头@50 fanhenei=饭盒内@50 fanhetou=饭盒头@50 ganjile=干极了@50 gaojile=高极了@50 guaershi=挂耳式@50 " +
        "guchuandao=骨传导@50 guofujin=锅附近@50 haojile=好极了@50 houjile=厚极了@50 huaijile=坏极了@50 huanraosheng=环绕声@50 " +
        "jiandaonei=剪刀内@50 jiandaotou=剪刀头@50 jianpannei=键盘内@50 jianpantou=键盘头@50 jingzinei=镜子内@50 " +
        "jingzitou=镜子头@50 jiujile=旧极了@50 kongdiaonei=空调内@50 kongdiaotou=空调头@50 kuaijile=快极了@50 " +
        "kuaizinei=筷子内@50 kuaizitou=筷子头@50 kuanjile=宽极了@50 kuzinei=裤子内@50 kuzitou=裤子头@50 laojile=老极了@50 " +
        "lengjile=冷极了@50 liangjile=亮极了@50 liangjile=凉极了@50 litisheng=立体声@50 maikefeng=麦克风@50 mangjile=忙极了@50 " +
        "manjile=慢极了@50 maojinnei=毛巾内@50 maojintou=毛巾头@50 maozinei=帽子内@50 maozitou=帽子头@50 nuanjile=暖极了@50 " +
        "pangjile=胖极了@50 panzinei=盘子内@50 panzitou=盘子头@50 pingbannei=平板内@50 pingbantou=平板头@50 pingmunei=屏幕内@50 " +
        "pingmutou=屏幕头@50 qianbaonei=钱包内@50 qianbaotou=钱包头@50 qiangjile=强极了@50 rejile=热极了@50 ruanjile=软极了@50 " +
        "ruershi=入耳式@50 ruojile=弱极了@50 shachenbao=沙尘暴@50 shaojile=少极了@50 shaozinei=勺子内@50 shaozitou=勺子头@50 " +
        "shijile=湿极了@50 shoubiaonei=手表内@50 shoubiaotou=手表头@50 shouhuannei=手环内@50 shouhuantou=手环头@50 " +
        "shoujile=瘦极了@50 shoujinei=手机内@50 shoujitou=手机头@50 shoutaonei=手套内@50 shoutaotou=手套头@50 " +
        "shuangshengdao=双声道@50 shubiaonei=鼠标内@50 shubiaotou=鼠标头@50 shuibeinei=水杯内@50 shuibeitou=水杯头@50 " +
        "shuzinei=梳子内@50 shuzitou=梳子头@50 tiemonei=贴膜内@50 tiemotou=贴膜头@50 toudaishi=头戴式@50 wanfujin=碗附近@50 " +
        "wanjile=晚极了@50 wazinei=袜子内@50 wazitou=袜子头@50 weijinnei=围巾内@50 weijintou=围巾头@50 wuxianchong=无线充@50 " +
        "xiangjinei=相机内@50 xiangjitou=相机头@50 xianjile=闲极了@50 xiaojile=小极了@50 xiezinei=鞋子内@50 xiezitou=鞋子头@50 " +
        "xijile=细极了@50 xinjile=新极了@50 yangshengqi=扬声器@50 yanjingnei=眼镜内@50 yanjingtou=眼镜头@50 yashuanei=牙刷内@50 " +
        "yashuatou=牙刷头@50 yifunei=衣服内@50 yifutou=衣服头@50 yingjile=硬极了@50 yinxiangnei=音箱内@50 yinxiangtou=音箱头@50 " +
        "yunbeifen=云备份@50 yunkongjian=云空间@50 yusannei=雨伞内@50 yusantou=雨伞头@50 zaojile=早极了@50 zhaijile=窄极了@50 " +
        "zhijianei=支架内@50 zhijiatou=支架头@50 ziwaixian=紫外线@50 zongkongjian=总空间@50 banbengengxin=版本更新@50 " +
        "baobaofujin=包包附近@50 baohukenei=保护壳内@50 baohuketou=保护壳头@50 beifenshuju=备份数据@50 beizifujin=被子附近@50 " +
        "bijibennei=笔记本内@50 bijibentou=笔记本头@50 bingxiangfujin=冰箱附近@50 chongdianqinei=充电器内@50 " +
        "chongdianqitou=充电器头@50 chuangdanfujin=床单附近@50 dayinjinei=打印机内@50 dayinjitou=打印机头@50 " +
        "dianchifujin=电池附近@50 dianfanbaonei=电饭煲内@50 dianfanbaotou=电饭煲头@50 dianfengshannei=电风扇内@50 " +
        "dianfengshantou=电风扇头@50 diannaofujin=电脑附近@50 dianshifujin=电视附近@50 erjifujin=耳机附近@50 " +
        "fanhefujin=饭盒附近@50 fanxiangchongdian=反向充电@50 ganghuamonei=钢化膜内@50 ganghuamotou=钢化膜头@50 " +
        "gaoqingyinzhi=高清音质@50 huifushuju=恢复数据@50 jiandaofujin=剪刀附近@50 jianpanfujin=键盘附近@50 " +
        "jiashiqinei=加湿器内@50 jiashiqitou=加湿器头@50 jinghuaqinei=净化器内@50 jinghuaqitou=净化器头@50 " +
        "jingzifujin=镜子附近@50 kongdiaofujin=空调附近@50 kuaizifujin=筷子附近@50 kuzifujin=裤子附近@50 lanyaerji=蓝牙耳机@50 " +
        "liangpingxuhang=亮屏续航@50 luyouqinei=路由器内@50 luyouqitou=路由器头@50 maojinfujin=毛巾附近@50 maozifujin=帽子附近@50 " +
        "panzifujin=盘子附近@50 pingbanfujin=平板附近@50 pingmufujin=屏幕附近@50 qianbaofujin=钱包附近@50 " +
        "qingdushiyong=轻度使用@50 qinglilaji=清理垃圾@50 reshuiqinei=热水器内@50 reshuiqitou=热水器头@50 " +
        "richangshiyong=日常使用@50 ruanjiangengxin=软件更新@50 sanjiandaohang=三键导航@50 saodijinei=扫地机内@50 " +
        "saodijitou=扫地机头@50 shaozifujin=勺子附近@50 shengjixitong=升级系统@50 shengyukongjian=剩余空间@50 " +
        "shifangkongjian=释放空间@50 shoubiaofujin=手表附近@50 shouhuanfujin=手环附近@50 shoujifujin=手机附近@50 " +
        "shoushidaohang=手势导航@50 shoutaofujin=手套附近@50 shubiaofujin=鼠标附近@50 shuibeifujin=水杯附近@50 " +
        "shujuxiannei=数据线内@50 shujuxiantou=数据线头@50 shuzifujin=梳子附近@50 tiemofujin=贴膜附近@50 tongbushuju=同步数据@50 " +
        "tongtoumoshi=通透模式@50 wazifujin=袜子附近@50 weibolunei=微波炉内@50 weibolutou=微波炉头@50 weijinfujin=围巾附近@50 " +
        "wusunyinzhi=无损音质@50 xiangjifujin=相机附近@50 xianshiqinei=显示器内@50 xianshiqitou=显示器头@50 " +
        "xiezifujin=鞋子附近@50 xiyijinei=洗衣机内@50 xiyijitou=洗衣机头@50 yanjingfujin=眼镜附近@50 yashuafujin=牙刷附近@50 " +
        "yifufujin=衣服附近@50 yingyonggengxin=应用更新@50 yinxiangfujin=音箱附近@50 yiyongkongjian=已用空间@50 " +
        "youxianerji=有线耳机@50 yusanfujin=雨伞附近@50 zhanyongkongjian=占用空间@50 zhijiafujin=支架附近@50 " +
        "zhongdushiyong=重度使用@50 zhudongjiangzao=主动降噪@50 baohukefujin=保护壳附近@50 bijibenfujin=笔记本附近@50 " +
        "chongdianqifujin=充电器附近@50 dayinjifujin=打印机附近@50 dianfanbaofujin=电饭煲附近@50 dianfengshanfujin=电风扇附近@50 " +
        "ganghuamofujin=钢化膜附近@50 jiashiqifujin=加湿器附近@50 jinghuaqifujin=净化器附近@50 luyouqifujin=路由器附近@50 " +
        "quanmianpingshoushi=全面屏手势@50 reshuiqifujin=热水器附近@50 saodijifujin=扫地机附近@50 shujuxianfujin=数据线附近@50 " +
        "weibolufujin=微波炉附近@50 xianshiqifujin=显示器附近@50 xiyijifujin=洗衣机附近@50 aozhou=熬粥@49 baifang=摆放@49 " +
        "banjia=搬家@49 baotang=煲汤@49 beihuo=备货@49 biaojia=标价@49 changge=唱歌@49 chaocai=炒菜@49 daihuo=带货@49 " +
        "dasao=打扫@49 diaoyu=钓鱼@49 dingjia=定价@49 dushu=读书@49 guanshang=关上@49 haijia=还价@49 hejia=核价@49 " +
        "huahua=画画@49 jiangjia=讲价@49 jiangjia=降价@49 jiaoshui=浇水@49 kanbao=看报@49 kanshu=看书@49 maicai=卖菜@49 " +
        "maihuo=买货@49 maihuo=卖货@49 manzeng=满赠@49 pashan=爬山@49 qiaomen=敲门@49 qiche=骑车@49 qiecai=切菜@49 " +
        "qilai=起来@49 qingcang=清仓@49 shanglou=上楼@49 shifei=施肥@49 shouge=收割@49 shuaimai=甩卖@49 shuixia=睡下@49 " +
        "suomen=锁门@49 tangxia=躺下@49 tanjia=谈价@49 tejia=特价@49 tiaowu=跳舞@49 tingge=听歌@49 tiqiu=踢球@49 tuku=图库@49 " +
        "tunhuo=囤货@49 wangpan=网盘@49 xiache=下车@49 xialou=下楼@49 xiangce=相册@49 xiaoyi=小艺@49 xicai=洗菜@49 " +
        "xiezi=写字@49 xijiao=洗脚@49 xinglai=醒来@49 xishou=洗手@49 xunjia=询价@49 yanhuo=验货@49 yunpan=云盘@49 " +
        "zengji=增肌@49 zhangjia=涨价@49 zhanqi=站起@49 zhengfan=蒸饭@49 zhongcai=种菜@49 zhufan=煮饭@49 zihao=字号@49 " +
        "ziti=字体@49 zuoxia=坐下@49 bandongxi=搬东西@49 butiejia=补贴价@49 caboli=擦玻璃@49 cazhuozi=擦桌子@49 " +
        "chuchangjia=出厂价@49 dalanqiu=打篮球@49",
        "diudongxi=丢东西@49 fangdongxi=放东西@49 guobujia=国补价@49 huiyuanjia=会员价@49 jiandongxi=捡东西@49 " +
        "jidongxi=寄东西@49 jinhuojia=进货价@49 kandianshi=看电视@49 kandianying=看电影@49 kanxinwen=看新闻@49 " +
        "liulanqi=浏览器@49 lushipin=录视频@49 nadongxi=拿东西@49 paishipin=拍视频@49 shoudongxi=收东西@49 songdongxi=送东西@49 " +
        "taidongxi=抬东西@49 tuangoujia=团购价@49 wuzhangai=无障碍@49 xiaoshoujia=销售价@49 yikoujia=一口价@49 " +
        "zhaodongxi=找东西@49 zhehoujia=折后价@49 dapingpangqiu=打乒乓球@49 dayumaoqiu=打羽毛球@49 dongtaibizhi=动态壁纸@49 " +
        "huyanmoshi=护眼模式@49 jianyimoshi=简易模式@49 laonianmoshi=老年模式@49 liangdudiaojie=亮度调节@49 " +
        "mingmabiaojia=明码标价@49 qiansemoshi=浅色模式@49 shensemoshi=深色模式@49 sousuoyinqing=搜索引擎@49 " +
        "suopingbizhi=锁屏壁纸@49 tianmaojingling=天猫精灵@49 wenjianguanli=文件管理@49 xianshidaxiao=显示大小@49 " +
        "xiaoaitongxue=小爱同学@49 xiaoduyinxiang=小度音箱@49 youxizhongxin=游戏中心@49 yuedumoshi=阅读模式@49 " +
        "zhinengzhushou=智能助手@49 zhuomianbizhi=桌面壁纸@49 zhutibizhi=主题壁纸@49 zidongliangdu=自动亮度@49 " +
        "qingshaonianmoshi=青少年模式@49 aohen=凹痕@48 baocuo=报错@48 bengkui=崩溃@48 bianse=变色@48 bianxing=变形@48 " +
        "chexian=车险@48 daopang=刀旁@48 diaoqi=掉漆@48 duanlie=断裂@48 duijiang=兑奖@48 fahei=发黑@48 fahuang=发黄@48 " +
        "famei=发霉@48 fangchao=防潮@48 fangdao=防盗@48 fangdong=防冻@48 fanghua=防滑@48 fanghuo=防火@48 fangshai=防晒@48 " +
        "fangshuai=防摔@48 fangxiu=防锈@48 fangzhen=防震@48 fudai=福袋@48 fushi=腐蚀@48 gubao=鼓包@48 guopang=锅旁@48 " +
        "huahen=划痕@48 huifei=会费@48 jinshui=进水@48 jishui=积水@48 kaijiang=开奖@48 laohua=老化@48 lingjiang=领奖@48 " +
        "lingquan=领券@48 louqi=漏气@48 loushui=漏水@48 louye=漏液@48 louyou=漏油@48 mifeng=密封@48 mosun=磨损@48 " +
        "naigua=耐刮@48 naihua=耐划@48 naila=耐拉@48 naimo=耐磨@48 naiwan=耐弯@48 naiya=耐压@48 naiyong=耐用@48 " +
        "naizang=耐脏@48 naizhe=耐折@48 nianfei=年费@48 paiqi=排气@48 paishui=排水@48 paiyan=排烟@48 pengzhang=膨胀@48 " +
        "polie=破裂@48 shantui=闪退@48 shaohuai=烧坏@48 shengxiu=生锈@48 shenshui=渗水@48 shouxian=寿险@48 " +
        "shuaihuai=摔坏@48 songdong=松动@48 tongfeng=通风@48 touqi=透气@48 tuise=褪色@48 tuoluo=脱落@48 wanpang=碗旁@48 " +
        "xuefei=学费@48 yahuai=压坏@48 yanghua=氧化@48 yibao=医保@48 yichang=异常@48 yike=易渴@48 yiku=易哭@48 yikun=易困@48 " +
        "yilei=易累@48 yixiao=易笑@48 yongquan=用券@48 youfei=油费@48 youfei=邮费@48 yuezu=月租@48 yunfei=运费@48 " +
        "zhongqi=重启@48 ansile=暗死了@48 anzhuangfei=安装费@48 baobaopang=包包旁@48 baosile=薄死了@48 baoxianfei=保险费@48 " +
        "baoxiudan=保修单@48 baoxiuka=保修卡@48 baoyangfei=保养费@48 beizipang=被子旁@48 bingxiangpang=冰箱旁@48 " +
        "caichanxian=财产险@48 changsile=长死了@48 chongzhika=充值卡@48 chuangdanpang=床单旁@48 chuzhika=储值卡@48 " +
        "cusile=粗死了@48 daijinquan=代金券@48 daozhouwei=刀周围@48 dasile=大死了@48 dianchipang=电池旁@48 " +
        "diannaopang=电脑旁@48 dianshipang=电视旁@48 diaoshifei=调试费@48 dikouquan=抵扣券@48 disile=低死了@48 " +
        "duansile=短死了@48 duosile=多死了@48 erjipang=耳机旁@48 fangfushe=防辐射@48 fangfushi=防腐蚀@48 fangjingdian=防静电@48 " +
        "fanglanguang=防蓝光@48 fanhepang=饭盒旁@48 gansile=干死了@48 gaosile=高死了@48 gouwuka=购物卡@48 guaguale=刮刮乐@48 " +
        "guolufei=过路费@48 guozhouwei=锅周围@48 haosile=好死了@48 housile=厚死了@48 huaisile=坏死了@48 huoshifei=伙食费@48 " +
        "jiandaopang=剪刀旁@48 jianpanpang=键盘旁@48 jiaotongfei=交通费@48 jifenka=积分卡@48 jingzipang=镜子旁@48 " +
        "jiusile=旧死了@48 kongdiaopang=空调旁@48 kuaidifei=快递费@48 kuaisile=快死了@48 kuaizipang=筷子旁@48 " +
        "kuansile=宽死了@48 kuzipang=裤子旁@48 laosile=老死了@48 lengsile=冷死了@48 liangsile=亮死了@48 liangsile=凉死了@48 " +
        "lipinka=礼品卡@48 liuliangbao=流量包@48 mangsile=忙死了@48 mansile=慢死了@48 maojinpang=毛巾旁@48 maozipang=帽子旁@48 " +
        "naichongji=耐冲击@48 naidiwen=耐低温@48 naifushi=耐腐蚀@48 naigaowen=耐高温@48 nailaohua=耐老化@48 naipilao=耐疲劳@48 " +
        "nuansile=暖死了@48 pangsile=胖死了@48 panzipang=盘子旁@48 peixunfei=培训费@48 pingbanpang=平板旁@48 " +
        "pingmupang=屏幕旁@48 qianbaopang=钱包旁@48 qiangsile=强死了@48 resile=热死了@48 ruansile=软死了@48 ruosile=弱死了@48 " +
        "shaosile=少死了@48 shaozipang=勺子旁@48 shenchefei=审车费@48 shisile=湿死了@48 shoubiaopang=手表旁@48 " +
        "shouhuanpang=手环旁@48 shoujipang=手机旁@48 shousile=瘦死了@48 shoutaopang=手套旁@48 shubenfei=书本费@48 " +
        "shubiaopang=鼠标旁@48 shuibeipang=水杯旁@48 shuzipang=梳子旁@48 taocanfei=套餐费@48 tiemopang=贴膜旁@48 " +
        "tingchefei=停车费@48 wansile=晚死了@48 wanzhouwei=碗周围@48 wazipang=袜子旁@48 weijinpang=围巾旁@48 " +
        "weixiudan=维修单@48 xiangjipang=相机旁@48 xianjinquan=现金券@48 xiansile=闲死了@48 xiaosile=小死了@48 " +
        "xichefei=洗车费@48 xiezipang=鞋子旁@48 xinsile=新死了@48 xisile=细死了@48 yanjingpang=眼镜旁@48 yashuapang=牙刷旁@48 " +
        "yianzhuang=易安装@48 yibaocun=易保存@48 yibianzhi=易变质@48 yicaozuo=易操作@48 yichaixie=易拆卸@48 yichucuo=易出错@48 " +
        "yichuhan=易出汗@48 yidiushi=易丢失@48 yifapang=易发胖@48 yifupang=衣服旁@48 yiganmao=易感冒@48 yiguomin=易过敏@48 " +
        "yihunxiao=易混淆@48 yijiaolv=易焦虑@48 yijidong=易激动@48 yijinzhang=易紧张@48 yingsile=硬死了@48 " +
        "yinxiangpang=音箱旁@48 yipilao=易疲劳@48 yiqingxi=易清洗@48 yishanghuo=易上火@48 yishangshou=易上手@48 " +
        "yishengqi=易生气@48 yishimian=易失眠@48 yisunhuai=易损坏@48 yituofa=易脱发@48 yiwaixian=意外险@48 yiweihu=易维护@48 " +
        "yixiedai=易携带@48 yusanpang=雨伞旁@48 zaosile=早死了@48 zerenxian=责任险@48 zhaisile=窄死了@48 zhijiapang=支架旁@48 " +
        "zhongjixian=重疾险@48 zhusufei=住宿费@48 baobaozhouwei=包包周围@48 baohukepang=保护壳旁@48 beizizhouwei=被子周围@48 " +
        "bijibenpang=笔记本旁@48 bingxiangzhouwei=冰箱周围@48 chongdianqipang=充电器旁@48 chuangdanzhouwei=床单周围@48 " +
        "dayinjipang=打印机旁@48 dianchizhouwei=电池周围@48 dianfanbaopang=电饭煲旁@48 dianfengshanpang=电风扇旁@48 " +
        "diannaozhouwei=电脑周围@48 dianshizhouwei=电视周围@48 erjizhouwei=耳机周围@48 fanhezhouwei=饭盒周围@48 " +
        "ganghuamopang=钢化膜旁@48 gongshangbaoxian=工伤保险@48 guzhangxianxiang=故障现象@48 guzhangyuanyin=故障原因@48 " +
        "jiancebaogao=检测报告@48 jiandaozhouwei=剪刀周围@48 jianpanzhouwei=键盘周围@48 jiashiqipang=加湿器旁@48 " +
        "jinghuaqipang=净化器旁@48 jingzizhouwei=镜子周围@48 kongdiaozhouwei=空调周围@48 kuaizizhouwei=筷子周围@48 " +
        "kuzizhouwei=裤子周围@48 luyouqipang=路由器旁@48 maojinzhouwei=毛巾周围@48 maozizhouwei=帽子周围@48 " +
        "panzizhouwei=盘子周围@48 pingbanzhouwei=平板周围@48 pingmuzhouwei=屏幕周围@48 qianbaozhouwei=钱包周围@48 " +
        "renweisunhuai=人为损坏@48 reshuiqipang=热水器旁@48 saodijipang=扫地机旁@48 shangyebaoxian=商业保险@48 " +
        "shaozizhouwei=勺子周围@48 shengyubaoxian=生育保险@48 shiyebaoxian=失业保险@48 shoubiaozhouwei=手表周围@48 " +
        "shouhuanzhouwei=手环周围@48 shoujizhouwei=手机周围@48 shoutaozhouwei=手套周围@48 shubiaozhouwei=鼠标周围@48 " +
        "shuibeizhouwei=水杯周围@48 shujuxianpang=数据线旁@48 shuzizhouwei=梳子周围@48 tiemozhouwei=贴膜周围@48 " +
        "wazizhouwei=袜子周围@48 weibolupang=微波炉旁@48 weijinzhouwei=围巾周围@48 wufaanzhuang=无法安装@48 " +
        "wufabaoxiu=无法保修@48 wufachongdian=无法充电@48 wufadakai=无法打开@48 wufadenglu=无法登录@48 wufafasong=无法发送@48 " +
        "wufaguanbi=无法关闭@48 wufahuanhuo=无法换货@48 wufajieshou=无法接收@48 wufakaiji=无法开机@48 wufalianwang=无法联网@48 " +
        "wufashanchu=无法删除@48 wufashangchuan=无法上传@48 wufashibie=无法识别@48 wufashiyong=无法使用@48 wufatuihuo=无法退货@48 " +
        "wufatuikuan=无法退款@48 wufaxiazai=无法下载@48 wufazhifu=无法支付@48 wufazhuce=无法注册@48 xiangjizhouwei=相机周围@48 " +
        "xianshiqipang=显示器旁@48 xiezizhouwei=鞋子周围@48 xiyijipang=洗衣机旁@48 yanbaofuwu=延保服务@48 " +
        "yanglaobaoxian=养老保险@48 yanjingzhouwei=眼镜周围@48 yashuazhouwei=牙刷周围@48 yifuzhouwei=衣服周围@48 " +
        "yiliaobaoxian=医疗保险@48 yinxiangzhouwei=音箱周围@48 yusanzhouwei=雨伞周围@48 zhengchangyunxing=正常运行@48 " +
        "zhijiazhouwei=支架周围@48 baohukezhouwei=保护壳周围@48 baoxianfeishangdiao=保险费上调@48 bijibenzhouwei=笔记本周围@48 " +
        "chongdianqizhouwei=充电器周围@48 dayinjizhouwei=打印机周围@48 dianfanbaozhouwei=电饭煲周围@48 " +
        "dianfengshanzhouwei=电风扇周围@48 feirenweisunhuai=非人为损坏@48 ganghuamozhouwei=钢化膜周围@48 " +
        "guolebaoxiuqi=过了保修期@48 jiashiqizhouwei=加湿器周围@48 jinghuaqizhouwei=净化器周围@48 luyouqizhouwei=路由器周围@48 " +
        "reshuiqizhouwei=热水器周围@48 saodijizhouwei=扫地机周围@48 shujuxianzhouwei=数据线周围@48 weiboluzhouwei=微波炉周围@48 " +
        "xianshiqizhouwei=显示器周围@48 xiyijizhouwei=洗衣机周围@48 zaibaoxiuqinei=在保修期内@48 zhufanggongjijin=住房公积金@48 " +
        "baiban=白班@47 baoxiao=报销@47 buka=补卡@47 canbu=餐补@47 chebu=车补@47 chucha=出差@47 cizhi=辞职@47 cunqian=存钱@47 " +
        "daka=打卡@47 daoban=倒班@47 daoshui=倒水@47 diaoban=调班@47 dingban=顶班@47 dishui=递水@47 fangbu=房补@47 " +
        "fuqian=付钱@47 huabu=话补@47 huanban=换班@47 huanqian=还钱@47 huaqian=花钱@47 jiangxin=降薪@47 jiaxin=加薪@47 " +
        "jieqian=借钱@47 jizhang=记账@47 kuanggong=旷工@47 liaotian=聊天@47 lizhi=离职@47 mianshi=面试@47 peiqian=赔钱@47 " +
        "qiandao=签到@47 qianqian=欠钱@47 qiantui=签退@47 qingzuo=请坐@47 queqin=缺勤@47 quqian=取钱@47 rangzuo=让座@47 " +
        "ruzhi=入职@47 sanke=散客@47 shengzhi=升职@47 shenqing=申请@47 shouqian=收钱@47 shuohua=说话@47 shuqian=数钱@47 " +
        "suanzhang=算账@47 tiaocao=跳槽@47 xiaojia=销假@47 yeban=夜班@47 zaotui=早退@47 zhaoqian=找钱@47 zhiban=值班@47 " +
        "zhuanqian=赚钱@47 baojialv=报价率@47 chengjiaolv=成交率@47 dachenglv=达成率@47 dakehu=大客户@47 fagongzi=发工资@47 " +
        "fugoulv=复购率@47 genjinlv=跟进率@47 huifanglv=回访率@47 jiabanfei=加班费@47 jindianlv=进店率@47 jixiaojiang=绩效奖@47",
        "kedanjia=客单价@47 keliuliang=客流量@47 kougongzi=扣工资@47 laokehu=老客户@47 linggongzi=领工资@47 " +
        "nianzhongjiang=年终奖@47 qingbaoguan=请保管@47 qingbaohan=请包涵@47 qingchushi=请出示@47 qingdafen=请打分@47 " +
        "qingdaihao=请带好@47 qingfangxin=请放心@47 qingfukuan=请付款@47 qinghaoping=请好评@47 qinghecha=请喝茶@47 " +
        "qinghedui=请核对@47 qingjiancha=请检查@47 qingjiandu=请监督@47 qingjianliang=请见谅@47 qinglijie=请理解@47 " +
        "qingmanzou=请慢走@47 qingpeihe=请配合@47 qingpingjia=请评价@47 qingpiping=请批评@47 qingqianzi=请签字@47 " +
        "qingqueren=请确认@47 qingsaoma=请扫码@47 qingshaodeng=请稍等@47 qingtigong=请提供@47 qingtuijian=请推荐@47 " +
        "qingxiangxin=请相信@47 qingxiaoxin=请小心@47 qingyanshou=请验收@47 qingzhichi=请支持@47 qingzhijiao=请指教@47 " +
        "qingzhunbei=请准备@47 qingzhuyi=请注意@47 qingzouhao=请走好@47 quanqinjiang=全勤奖@47 shijilv=试机率@47 " +
        "tingyinle=听音乐@47 tuihuolv=退货率@47 wanyouxi=玩游戏@47 weiwancheng=未完成@47 xiangmujiang=项目奖@47 " +
        "xiaokehu=小客户@47 xinkehu=新客户@47 yanshilv=演示率@47 yebanfei=夜班费@47 yichangdou=易长痘@47 yishaihei=易晒黑@47 " +
        "yishaishang=易晒伤@47 zhuanhualv=转化率@47 zhuanjieshao=转介绍@47 changjianwenti=常见问题@47 " +
        "chaoewancheng=超额完成@47 fuwubiaozhun=服务标准@47 fuwuguifan=服务规范@47 fuwuliucheng=服务流程@47 fuwuliyi=服务礼仪@47 " +
        "fuwupingjia=服务评价@47 fuwushuiping=服务水平@47 fuwutaidu=服务态度@47 fuwuyishi=服务意识@47 fuwuzhiliang=服务质量@47 " +
        "ganxiebaohan=感谢包涵@47 ganxiedengdai=感谢等待@47 ganxiedianzan=感谢点赞@47 ganxiefankui=感谢反馈@47 " +
        "ganxiefenxiang=感谢分享@47 ganxieguanglin=感谢光临@47 ganxieguanzhu=感谢关注@47 ganxiehaoping=感谢好评@47 " +
        "ganxiehezuo=感谢合作@47 ganxiejiandu=感谢监督@47 ganxiejianliang=感谢见谅@47 ganxiejianyi=感谢建议@47 " +
        "ganxielijie=感谢理解@47 ganxieliuyan=感谢留言@47 ganxienaixin=感谢耐心@47 ganxiepeiban=感谢陪伴@47 " +
        "ganxiepeihe=感谢配合@47 ganxiepingjia=感谢评价@47 ganxiepinglun=感谢评论@47 ganxiepiping=感谢批评@47 " +
        "ganxieshoucang=感谢收藏@47 ganxietuijian=感谢推荐@47 ganxiexinren=感谢信任@47 ganxiexuanze=感谢选择@47 " +
        "ganxiezhichi=感谢支持@47 ganxiezhijiao=感谢指教@47 ganxiezhuanfa=感谢转发@47 gaowenbutie=高温补贴@47 " +
        "gerenkehu=个人客户@47 gerenticheng=个人提成@47 gerenyeji=个人业绩@47 guzhangpaicha=故障排查@47 " +
        "huanyingzailai=欢迎再来@47 jiatingkehu=家庭客户@47 jiedaikehu=接待客户@47 jieriguanhuai=节日关怀@47 " +
        "kehufankui=客户反馈@47 kehugenjin=客户跟进@47 kehuguanhuai=客户关怀@47 kehuhuifang=客户回访@47 kehuliushi=客户流失@47 " +
        "kehumanyi=客户满意@47 kehupianhao=客户偏好@47 kehupingjia=客户评价@47 kehutousu=客户投诉@47 kehuweihu=客户维护@47 " +
        "kehuxuqiu=客户需求@47 kehuyusuan=客户预算@47 laoniankehu=老年客户@47 mendianyeji=门店业绩@47 mubiaokehu=目标客户@47 " +
        "nanxingkehu=男性客户@47 niandumubiao=年度目标@47 nianqingkehu=年轻客户@47 nvxingkehu=女性客户@47 qianzaikehu=潜在客户@47 " +
        "qinggenwolai=请跟我来@47 qingjiaweixin=请加微信@47 qingkanzheli=请看这里@47 qingliudianhua=请留电话@47 " +
        "qingliudizhi=请留地址@47 qingshiyixia=请试一下@47 qingtianbiaoge=请填表格@47 qingzhebianzou=请这边走@47 " +
        "qingzhuanjieshao=请转介绍@47 qiyekehu=企业客户@47 shengriguanhuai=生日关怀@47 shiyongjiqiao=使用技巧@47 " +
        "shouhouhuifang=售后回访@47 shouqianzixun=售前咨询@47 shouzhongfuwu=售中服务@47 songbiekehu=送别客户@47 " +
        "tuanduiticheng=团队提成@47 tuanduiyeji=团队业绩@47 tuangoukehu=团购客户@47 wanchengmubiao=完成目标@47 " +
        "xiaoshoumubiao=销售目标@47 xiaoshouticheng=销售提成@47 xueshengkehu=学生客户@47 yingjiekehu=迎接客户@47 " +
        "yixiangkehu=意向客户@47 yongjizhidao=用机指导@47 yuedumubiao=月度目标@47 zhongdiankehu=重点客户@47 " +
        "ganxiezhuanjieshao=感谢转介绍@47 manyidudiaocha=满意度调查@47 qingduibiyixia=请对比一下@47 " +
        "qingganshouyixia=请感受一下@47 qingkaolvyixia=请考虑一下@47 qinglejieyixia=请了解一下@47 qingtiyanyixia=请体验一下@47 " +
        "ancheng=暗橙@46 anfen=暗粉@46 anhong=暗红@46 anhuang=暗黄@46 anhui=暗灰@46 anlan=暗蓝@46 anlv=暗绿@46 anse=暗色@46 " +
        "anzi=暗紫@46 anzong=暗棕@46 caise=彩色@46 haoban=好搬@46 haocang=好藏@46 haochai=好拆@46 haochuan=好穿@46 " +
        "haodai=好带@46 haodiu=好丢@46 haodong=好懂@46 haofang=好放@46 haoguan=好管@46 haohai=好还@46 haohong=好哄@46 " +
        "haoji=好记@46 haojian=好捡@46 haojiao=好教@46 haojie=好借@46 haokai=好开@46 haola=好拉@46 haomai=好买@46 " +
        "haomai=好卖@46 haomo=好摸@46 haona=好拿@46 haopian=好骗@46 haoqi=好骑@46 haoshui=好睡@46 haosong=好送@46 " +
        "haotai=好抬@46 haotui=好推@46 haowen=好闻@46 haoxie=好卸@46 haoxing=好醒@46 haoxiu=好修@46 haoxue=好学@46 " +
        "haozhao=好找@46 haozhuang=好装@46 haozou=好走@46 haozu=好租@46 haozuo=好坐@46 heibai=黑白@46 huangse=黄色@46 " +
        "lengse=冷色@46 liangse=亮色@46 mise=米色@46 nanban=难搬@46 nancang=难藏@46 nanchai=难拆@46 nanchi=难吃@46 " +
        "nanchuan=难穿@46 nandai=难带@46 nandong=难懂@46 nanfang=难放@46 nanguan=难管@46 nanhai=难还@46 nanhe=难喝@46 " +
        "nanhong=难哄@46 nanji=难记@46 nanjiao=难教@46 nanjie=难借@46 nankai=难开@46 nankan=难看@46 nanla=难拉@46 " +
        "nanmai=难买@46 nanmai=难卖@46 nanna=难拿@46 nanqi=难骑@46 nanshui=难睡@46 nansong=难送@46 nantai=难抬@46 " +
        "nanting=难听@46 nantui=难推@46 nanwan=难玩@46 nanwen=难闻@46 nanxie=难卸@46 nanxing=难醒@46 nanxiu=难修@46 " +
        "nanxue=难学@46 nanyong=难用@46 nanzhao=难找@46 nanzhuang=难装@46 nanzou=难走@46 nanzu=难租@46 nanzuo=难坐@46 " +
        "nuanse=暖色@46 qianse=浅色@46 shense=深色@46 xingse=杏色@46 zongse=棕色@46 anhuaile=暗坏了@46 anyezi=暗夜紫@46 " +
        "baohelv=薄荷绿@46 baohuaile=薄坏了@46 bingchuanbai=冰川白@46 bingchuanlan=冰川蓝@46 bingyuanse=冰原色@46 " +
        "cangqingse=藏青色@46 changhuaile=长坏了@46 cuhuaile=粗坏了@46 dahuaile=大坏了@46 dihuaile=低坏了@46 " +
        "duanhuaile=短坏了@46 duohuaile=多坏了@46 feicuilv=翡翠绿@46 ganhuaile=干坏了@46 gaohuaile=高坏了@46 " +
        "haiyanglan=海洋蓝@46 haoguanmen=好关门@46 haohuaile=好坏了@46 haokaimen=好开门@46 houhuaile=厚坏了@46 " +
        "huaihuaile=坏坏了@46 huancaise=幻彩色@46 huanyinghei=幻影黑@46 hushuilan=湖水蓝@46 jianbianse=渐变色@46 " +
        "jiaotangzong=焦糖棕@46 jiguanglv=极光绿@46 jiguangse=极光色@46 jiuhongse=酒红色@46 jiuhuaile=旧坏了@46 " +
        "junlvse=军绿色@46 kafeizong=咖啡棕@46 kaqise=卡其色@46 kuaihuaile=快坏了@46 kuanhuaile=宽坏了@46 laohuaile=老坏了@46 " +
        "lenghuaile=冷坏了@46 lianghuaile=亮坏了@46 lianghuaile=凉坏了@46 liangmianhei=亮面黑@46 liuguangyin=流光银@46 " +
        "manghuaile=忙坏了@46 manhuaile=慢坏了@46 meiguifen=玫瑰粉@46 meiguijin=玫瑰金@46 meiyinghei=魅影黑@46 " +
        "mitaofen=蜜桃粉@46 moshahei=磨砂黑@46 naichase=奶茶色@46 naiyouse=奶油色@46 ningmenghuang=柠檬黄@46 " +
        "nuanhuaile=暖坏了@46 panghuaile=胖坏了@46 putaozi=葡萄紫@46 qianghuaile=强坏了@46 qiezizi=茄子紫@46 rehuaile=热坏了@46 " +
        "ruanhuaile=软坏了@46 ruohuaile=弱坏了@46 shaohuaile=少坏了@46 shihuaile=湿坏了@46 shimose=石墨色@46 " +
        "shouhuaile=瘦坏了@46 taikonghui=太空灰@46 tiankonglan=天空蓝@46 wanhuaile=晚坏了@46 wuyese=午夜色@46 " +
        "xiangbingjin=香槟金@46 xiangyabai=象牙白@46 xianhuaile=闲坏了@46 xiaohuaile=小坏了@46 xihuaile=细坏了@46 " +
        "xingguangse=星光色@46 xingkonghei=星空黑@46 xinhuaile=新坏了@46 xueshanbai=雪山白@46 xueyubai=雪域白@46 " +
        "yaguanghei=哑光黑@46 yanmaise=燕麦色@46 yaoshihei=曜石黑@46 yinghuafen=樱花粉@46 yinghuaile=硬坏了@46 " +
        "yuanfenglan=远峰蓝@46 yueguangbai=月光白@46 zaohuaile=早坏了@46 zhaihuaile=窄坏了@46 zhenzhubai=珍珠白@46 " +
        "zhongxingse=中性色@46 bianselongse=变色龙色@46 ganxieanzhuang=感谢安装@46 ganxiebaoyang=感谢保养@46 " +
        "ganxiebeifen=感谢备份@46 ganxiebuzhi=感谢布置@46 ganxiecanguan=感谢参观@46 ganxiechenlie=感谢陈列@46 " +
        "ganxiechuanda=感谢穿搭@46 ganxiedaodian=感谢到店@46 ganxiedapei=感谢搭配@46 ganxiedasao=感谢打扫@46 " +
        "ganxiedayi=感谢答疑@46 ganxiedianji=感谢点击@46 ganxiedianqing=感谢店庆@46 ganxiedinggou=感谢订购@46 " +
        "ganxieduibi=感谢对比@46 ganxiefudao=感谢辅导@46 ganxiegengxin=感谢更新@46 ganxiegoumai=感谢购买@46 " +
        "ganxieguankan=感谢观看@46 ganxiehuazhuang=感谢化妆@46 ganxiehuifu=感谢恢复@46 ganxiehuli=感谢护理@46 " +
        "ganxiejiance=感谢检测@46 ganxiejiangjie=感谢讲解@46 ganxiejiangzuo=感谢讲座@46 ganxiejiaoxue=感谢教学@46 " +
        "ganxiejiehuo=感谢解惑@46 ganxiejieshao=感谢介绍@46 ganxiejieshi=感谢解释@46 ganxiejindian=感谢进店@46 " +
        "ganxielejie=感谢了解@46 ganxielingting=感谢聆听@46 ganxieliulan=感谢浏览@46 ganxiemeifa=感谢美发@46 " +
        "ganxiemeijia=感谢美甲@46 ganxiemeirong=感谢美容@46 ganxiepeixun=感谢培训@46 ganxieqingli=感谢清理@46 " +
        "ganxiesheji=感谢设计@46 ganxieshengji=感谢升级@46 ganxieshiyong=感谢使用@46 ganxieshiyong=感谢试用@46 " +
        "ganxieshoukan=感谢收看@46 ganxieshouke=感谢授课@46 ganxieshoushi=感谢收拾@46 ganxieshuoming=感谢说明@46 " +
        "ganxiesixin=感谢私信@46 ganxietiyan=感谢体验@46 ganxietongbu=感谢同步@46 ganxieweixiu=感谢维修@46 " +
        "ganxiexiazai=感谢下载@46 ganxiexunwen=感谢询问@46 ganxieyanshi=感谢演示@46 ganxieyuding=感谢预订@46 " +
        "ganxieyuedu=感谢阅读@46 ganxieyuyue=感谢预约@46 ganxiezaoxing=感谢造型@46 ganxiezhanshi=感谢展示@46 " +
        "ganxiezhengli=感谢整理@46 ganxiezhidao=感谢指导@46 ganxiezhuangshi=感谢装饰@46 ganxiezhuangxiu=感谢装修@46 " +
        "ganxiezixun=感谢咨询@46 qiaokelizong=巧克力棕@46 qingjinshise=青金石色@46 xiangrikuihuang=向日葵黄@46 " +
        "xunyicaozi=薰衣草紫@46 baisetaijinshu=白色钛金属@46 ganxiefabuhui=感谢发布会@46 ganxiefenxianghui=感谢分享会@46 " +
        "ganxiejiaoliuhui=感谢交流会@46 ganxiepinjianhui=感谢品鉴会@46 ganxieqingcanghui=感谢清仓会@46 " +
        "ganxieshiyonghui=感谢试用会@46 ganxietemaihui=感谢特卖会@46 ganxietiyanhui=感谢体验会@46 ganxietuangouhui=感谢团购会@46 " +
        "ganxietuijiehui=感谢推介会@46 ganxieyantaohui=感谢研讨会@46 ganxiezhounianqing=感谢周年庆@46 " +
        "ganxiezuotanhui=感谢座谈会@46 heisetaijinshu=黑色钛金属@46 lansetaijinshu=蓝色钛金属@46 yuansetaijinshu=原色钛金属@46 " +
        "baicha=白茶@45 baizhou=白粥@45 bangbing=棒冰@45 banmian=拌面@45 beijing=背景@45 bingfen=冰粉@45 binggun=冰棍@45 " +
        "bingkuai=冰块@45 bingsha=冰沙@45 bingshui=冰水@45 caodian=槽点@45 chaomian=炒面@45 chaye=茶叶@45 daoli=道理@45 " +
        "dianzan=点赞@45 doufu=豆腐@45 doujiang=豆浆@45 dounai=豆奶@45 fagui=法规@45 fangshi=方式@45 fenda=芬达@45 " +
        "fenxiang=分享@45",
        "guiding=规定@45 guifan=规范@45 hongcha=红茶@45 huajuan=花卷@45 huanjing=环境@45 jiangcha=姜茶@45 jichu=基础@45 " +
        "kaobei=烤贝@45 kaochuan=烤串@45 kaoe=烤鹅@45 kaohao=烤蚝@45 kaoji=烤鸡@45 kaoluo=烤螺@45 kaoniu=烤牛@45 " +
        "kaorou=烤肉@45 kaoxia=烤虾@45 kaoxie=烤蟹@45 kaoya=烤鸭@45 kaoyang=烤羊@45 kaoyu=烤鱼@45 kaozhu=烤猪@45 kele=可乐@45 " +
        "lamian=拉面@45 leidian=泪点@45 leidian=雷点@45 lengmian=冷面@45 liangdian=亮点@45 liangfen=凉粉@45 " +
        "liangmian=凉面@45 liangpi=凉皮@45 liangshui=凉水@45 lvcha=绿茶@45 maidian=卖点@45 mangdian=盲点@45 " +
        "mengdian=萌点@45 menmian=焖面@45 nandian=难点@45 neirong=内容@45 pinglun=评论@45 qianti=前提@45 reshui=热水@45 " +
        "shaobing=烧饼@45 shiji=实际@45 shishi=事实@45 shoucang=收藏@45 shuangdian=爽点@45 suannai=酸奶@45 sumian=素面@45 " +
        "tangmian=汤面@45 tiaojian=条件@45 tiaoli=条例@45 tongdian=痛点@45 tucao=吐槽@45 wenshui=温水@45 xiaodian=笑点@45 " +
        "xingshi=形式@45 xuebi=雪碧@45 xuegao=雪糕@45 yaodian=要点@45 yenai=椰奶@45 yidian=疑点@45 youtiao=油条@45 " +
        "yuanli=原理@45 yuanze=原则@45 zhengmian=蒸面@45 zhenli=真理@45 zhenpi=真皮@45 zhenshi=真实@45 zhenxiang=真相@45 " +
        "zhidu=制度@45 zhongdian=重点@45 zhuanfa=转发@45 babaozhou=八宝粥@45 baikaishui=白开水@45 baizhuoxia=白灼虾@45 " +
        "baoyupian=爆鱼片@45 beimubai=贝母白@45 binghongcha=冰红茶@45 binglvcha=冰绿茶@45 bingqilin=冰淇淋@45 bolibai=玻璃白@45 " +
        "bolihei=玻璃黑@45 chaomianpian=炒面片@45 chaoyupian=炒鱼片@45 chunjingshui=纯净水@45 dalumian=打卤面@45 " +
        "dandanmian=担担面@45 daoxuemian=刀削面@45 doufunao=豆腐脑@45 dunyupian=炖鱼片@45 ganbanmian=干拌面@45 " +
        "gaoguanghei=高光黑@45 haixianmian=海鲜面@45 hongdouzhou=红豆粥@45 hongshaoyu=红烧鱼@45 hulutou=葫芦头@45 " +
        "jiaduobao=加多宝@45 jiangshuimian=浆水面@45 jianyupian=煎鱼片@45 jiroumian=鸡肉面@45 jiumianpian=揪面片@45 " +
        "juhuacha=菊花茶@45 kaobaoyu=烤鲍鱼@45 kaohaican=烤海参@45 kaolengmian=烤冷面@45 kaolongxia=烤龙虾@45 " +
        "kaomianjin=烤面筋@45 kaopangxie=烤螃蟹@45 kaoshanbei=烤扇贝@45 kaoshenghao=烤生蚝@45 kaoyouyu=烤鱿鱼@45 " +
        "kaoyupian=烤鱼片@45 kaozhangyu=烤章鱼@45 liuyupian=溜鱼片@45 liuyupian=熘鱼片@45 luosifen=螺蛳粉@45 " +
        "lvdouzhou=绿豆粥@45 majiangmian=麻酱面@45 meinianda=美年达@45 menyupian=焖鱼片@45 nanguazhou=南瓜粥@45 " +
        "ningmengcha=柠檬茶@45 ningmengshui=柠檬水@45 niuroumian=牛肉面@45 puercha=普洱茶@45 qingzhengyu=清蒸鱼@45 " +
        "qipaoshui=气泡水@45 reganmian=热干面@45 roujiamo=肉夹馍@45 saozimian=臊子面@45 shuanyupian=涮鱼片@45 " +
        "shuizhuyu=水煮鱼@45 suancaiyu=酸菜鱼@45 sudashui=苏打水@45 supibai=素皮白@45 supicheng=素皮橙@45 supifen=素皮粉@45 " +
        "supihei=素皮黑@45 supihui=素皮灰@45 supilan=素皮蓝@45 supilv=素皮绿@45 supizi=素皮紫@45 supizong=素皮棕@45 " +
        "tangcuyu=糖醋鱼@45 tangyupian=烫鱼片@45 taocibai=陶瓷白@45 wanglaoji=王老吉@45 wulongcha=乌龙茶@45 " +
        "xiaomizhou=小米粥@45 xingrennai=杏仁奶@45 yangchunmian=阳春面@45 yangroumian=羊肉面@45 yanmainai=燕麦奶@45 " +
        "yanmaizhou=燕麦粥@45 yumizhou=玉米粥@45 zhajiangmian=炸酱面@45 zhayupian=炸鱼片@45 zhengyupian=蒸鱼片@45 " +
        "zhuguangbai=珠光白@45 zhuroumian=猪肉面@45 zhuyupian=煮鱼片@45 anhuiliangfen=安徽凉粉@45 anyezhenpi=暗夜真皮@45 " +
        "aomenliangfen=澳门凉粉@45 baisezhenpi=白色真皮@45 banfaxize=办法细则@45 baohezhenpi=薄荷真皮@45 beimuzhenpi=贝母真皮@45 " +
        "bingchuanzhenpi=冰川真皮@45 bingyuanzhenpi=冰原真皮@45 bolizhenpi=玻璃真皮@45 cangqingzhenpi=藏青真皮@45 " +
        "chengsezhenpi=橙色真皮@45 congyoubanmian=葱油拌面@45 dingdingchaomian=丁丁炒面@45 feicuizhenpi=翡翠真皮@45 " +
        "fensezhenpi=粉色真皮@45 fujianliangfen=福建凉粉@45 gansuniangpi=甘肃酿皮@45 gaoguangzhenpi=高光真皮@45 " +
        "guangdongliangfen=广东凉粉@45 guangxiliangfen=广西凉粉@45 guilinmifen=桂林米粉@45 guizhouliangfen=贵州凉粉@45 " +
        "guizhoumifen=贵州米粉@45 guoqiaomixian=过桥米线@45 hainanliangfen=海南凉粉@45 haiyangzhenpi=海洋真皮@45 " +
        "heisezhenpi=黑色真皮@45 henanhuimian=河南烩面@45 hongsezhenpi=红色真皮@45 hongtangjiangcha=红糖姜茶@45 " +
        "huancaizhenpi=幻彩真皮@45 huangsezhenpi=黄色真皮@45 huanyingzhenpi=幻影真皮@45 hubeiliangfen=湖北凉粉@45 " +
        "huisezhenpi=灰色真皮@45 hunanliangfen=湖南凉粉@45 hunanmifen=湖南米粉@45 hushuizhenpi=湖水真皮@45 " +
        "jianbianzhenpi=渐变真皮@45 jiangsuliangfen=江苏凉粉@45 jiangximifen=江西米粉@45 jiaotangzhenpi=焦糖真皮@45 " +
        "jiguangzhenpi=极光真皮@45 jiuhongzhenpi=酒红真皮@45 junlvzhenpi=军绿真皮@45 kafeizhenpi=咖啡真皮@45 " +
        "kaopipixia=烤皮皮虾@45 kaoxiaolongxia=烤小龙虾@45 kaqizhenpi=卡其真皮@45 lansezhenpi=蓝色真皮@45 " +
        "lanzhoulamian=兰州拉面@45 liangmianzhenpi=亮面真皮@45 liuguangzhenpi=流光真皮@45 lvsezhenpi=绿色真皮@45 " +
        "meiguihuacha=玫瑰花茶@45 meiguizhenpi=玫瑰真皮@45 meiyingzhenpi=魅影真皮@45 misezhenpi=米色真皮@45 " +
        "mitaozhenpi=蜜桃真皮@45 molihuacha=茉莉花茶@45 moshazhenpi=磨砂真皮@45 naichazhenpi=奶茶真皮@45 naiyouzhenpi=奶油真皮@45 " +
        "ningmengzhenpi=柠檬真皮@45 ningxialiangpi=宁夏凉皮@45 putaozhenpi=葡萄真皮@45 qinghainiangpi=青海酿皮@45 " +
        "qingjinzhenpi=青金真皮@45 shamozhenpi=沙漠真皮@45 shandongjianbing=山东煎饼@45 shanxiliangpi=陕西凉皮@45 " +
        "shimozhenpi=石墨真皮@45 sichuanliangfen=四川凉粉@45 sichuanmifen=四川米粉@45 taikongzhenpi=太空真皮@45 " +
        "taiwanliangfen=台湾凉粉@45 taocizhenpi=陶瓷真皮@45 tiankongzhenpi=天空真皮@45 wuyezhenpi=午夜真皮@45 " +
        "xiangbingzhenpi=香槟真皮@45 xianggangliangfen=香港凉粉@45 xiangyazhenpi=象牙真皮@45 xicangliangfen=西藏凉粉@45 " +
        "xingguangzhenpi=星光真皮@45 xingkongzhenpi=星空真皮@45 xingsezhenpi=杏色真皮@45 xingshizhuyi=形式主义@45 " +
        "xinjiangliangpi=新疆凉皮@45 xueshanzhenpi=雪山真皮@45 xueyuzhenpi=雪域真皮@45 yaguangzhenpi=哑光真皮@45 " +
        "yangroupaomo=羊肉泡馍@45 yanmaizhenpi=燕麦真皮@45 yaoshizhenpi=曜石真皮@45 yibinranmian=宜宾燃面@45 " +
        "yinghuazhenpi=樱花真皮@45 youmendaxia=油焖大虾@45 yuanfengzhenpi=远峰真皮@45 yuansezhenpi=原色真皮@45 " +
        "yueguangzhenpi=月光真皮@45 yunnanliangfen=云南凉粉@45 yunnanmixian=云南米线@45 zhejiangliangfen=浙江凉粉@45 " +
        "zhenzhuzhenpi=珍珠真皮@45 zhongqingliangfen=重庆凉粉@45 zhongqingxiaomian=重庆小面@45 zhuguangzhenpi=珠光真皮@45 " +
        "zisezhenpi=紫色真皮@45 zongsezhenpi=棕色真皮@45 fengmiyouzicha=蜂蜜柚子茶@45 liangpiroujiamo=凉皮肉夹馍@45 " +
        "malaxiaolongxia=麻辣小龙虾@45 pidanshourouzhou=皮蛋瘦肉粥@45 qiaokelizhenpi=巧克力真皮@45 qishansaozimian=岐山臊子面@45 " +
        "shanxidaoxuemian=山西刀削面@45 shanxiyoupomian=陕西油泼面@45 suanrongxiaolongxia=蒜蓉小龙虾@45 " +
        "wuhanreganmian=武汉热干面@45 xunyicaozhenpi=薰衣草真皮@45 zhongqingsuanlafen=重庆酸辣粉@45 baifang=拜访@44 " +
        "banchang=班长@44 baoshui=报税@44 benjin=本金@44 bianhua=变化@44 bisai=比赛@44 bishui=避税@44 bushui=补税@44 " +
        "buzhu=补助@44 caice=猜测@44 caifang=采访@44 caiwu=财务@44 ceyan=测验@44 chashui=查税@44 chengjiu=成就@44 " +
        "chengnuo=承诺@44 chengren=承认@44 chizi=赤字@44 chongbai=崇拜@44 chufang=出访@44 chuna=出纳@44 dabai=打败@44 " +
        "dadu=打赌@44 daoqian=道歉@44 daying=答应@44 diaocha=调查@44 diaoyan=调研@44 dubo=赌博@44 duihua=对话@44 ehua=恶化@44 " +
        "faguan=法官@44 fangtan=访谈@44 fangwen=访问@44 fashi=发誓@44 fendou=奋斗@44 fenhong=分红@44 fouding=否定@44 " +
        "fouren=否认@44 fulian=妇联@44 fuxi=复习@44 fuzhai=负债@44 gaibian=改变@44 gaishan=改善@44 gonghui=工会@44 " +
        "gongke=功课@44 guancha=观察@44 guanjun=冠军@44 guanzhu=关注@44 guji=估计@44 guxi=股息@44 haoqi=好奇@44 " +
        "heping=和平@44 heshi=核实@44 hongli=红利@44 huiji=会计@44 jiangbei=奖杯@44 jiangdi=降低@44 jiangjun=将军@44 " +
        "jiangpai=奖牌@44 jiangzhuang=奖状@44 jianshao=减少@44 jianyan=检验@44 jiaojing=交警@44 jiaoshui=交税@44 " +
        "jiaotan=交谈@44 jiaowang=交往@44 jiaqiang=加强@44 jicha=稽查@44 jidu=嫉妒@44 jiehun=结婚@44 jiekuan=借款@44 " +
        "jieshi=结识@44 jieshui=节税@44 jijun=季军@44 jinbu=进步@44 jingjie=警戒@44 jingzheng=竞争@44 jinpai=金牌@44 " +
        "jintie=津贴@44 jubao=举报@44 juesuan=决算@44 junguan=军官@44 junren=军人@44 kanwang=看望@44 kaocha=考察@44 " +
        "kecheng=课程@44 kefu=克服@44 kelian=可怜@44 kemu=科目@44 kuisun=亏损@44 kuoda=扩大@44 lahei=拉黑@44 laifang=来访@44 " +
        "lejie=了解@44 lianai=恋爱@44 lianchang=连长@44 lianxi=练习@44 lihun=离婚@44 lijie=理解@44 loushui=漏税@44 " +
        "lvshi=律师@44 manyi=满意@44 mianshui=免税@44 mingci=名次@44 mosheng=陌生@44 nashui=纳税@44 paichang=排长@44 " +
        "panduan=判断@44 peifu=佩服@44 peiyang=培养@44 pinbo=拼搏@44 qiankuan=欠款@44 qingqiu=请求@44 quguan=取关@44 " +
        "rennai=忍耐@44 renshou=忍受@44 shanghui=商会@44 shaobing=哨兵@44 shengli=胜利@44 shengzi=生子@44 shenji=审计@44 " +
        "shensu=申诉@44 shibing=士兵@44 shiwang=失望@44 shiyan=实验@44 shiyan=试验@44 shiying=适应@44 shizhan=实战@44 " +
        "shouru=收入@44 shuilv=税率@44 shuiwu=税务@44 shuxi=熟悉@44 shuying=输赢@44 siling=司令@44 suopei=索赔@44 " +
        "tanhua=谈话@44 tansuo=探索@44 tanwang=探望@44 tanxin=谈心@44 tiaoxuan=挑选@44 tiaozheng=调整@44 tigao=提高@44 " +
        "tiwen=提问@44 tongpai=铜牌@44 tongqing=同情@44 toushui=偷税@44 tuibu=退步@44 tuishui=退税@44 weiquan=维权@44 " +
        "weiwen=慰问@44 wenping=文凭@44 xiangnian=想念@44 xianmu=羡慕@44 xiehui=协会@44 xiguan=习惯@44 xinren=信任@44 " +
        "xueli=学历@44 xueruo=削弱@44 xuewei=学位@44 xunlian=训练@44 xunluo=巡逻@44 yajun=亚军@44 yangyu=养育@44 " +
        "yanlian=演练@44 yanxi=演习@44 yanzheng=验证@44 yaoqing=邀请@44",
        "yingli=盈利@44 yingyu=盈余@44 yinpai=银牌@44 yishi=意识@44 yiwei=以为@44 yuanliang=原谅@44 yuanshuai=元帅@44 " +
        "yusuan=预算@44 yuxi=预习@44 zengjia=增加@44 zhaiquan=债权@44 zhaiwu=债务@44 zhandou=战斗@44 zhansheng=战胜@44 " +
        "zhanshi=战士@44 zhanzheng=战争@44 zhengshi=证实@44 zhengshu=证书@44 zhengwei=政委@44 zhichu=支出@44 " +
        "zhuanbian=转变@44 zhuanfang=专访@44 zhuanhuan=转换@44 zhuanye=专业@44 zichan=资产@44 zoufang=走访@44 " +
        "zunjing=尊敬@44 zuoye=作业@44 antoule=暗透了@44 banweihui=班委会@44 baotoule=薄透了@44 bolanhui=博览会@44 " +
        "caigouhui=采购会@44 changtoule=长透了@44 chengjidan=成绩单@44 cunweihui=村委会@44 cutoule=粗透了@44 " +
        "dangzhibu=党支部@44 datoule=大透了@44 dinghuohui=订货会@44 ditoule=低透了@44 duantoule=短透了@44 duotoule=多透了@44 " +
        "fabuhui=发布会@44 fenxianghui=分享会@44 gantoule=干透了@44 gaotoule=高透了@44 gonghuohui=供货会@44 " +
        "gongqingtuan=共青团@44 haotoule=好透了@44 hezuohui=合作会@44 houtoule=厚透了@44 huaitoule=坏透了@44 huijishi=会计师@44 " +
        "jianchaguan=检察官@44 jiaoliuhui=交流会@44 jiaoyihui=交易会@44 jiaweihui=家委会@44 jijinhui=基金会@44 " +
        "jiutoule=旧透了@44 juweihui=居委会@44 kaibiaohui=开标会@44 kuaitoule=快透了@44 kuantoule=宽透了@44 laotoule=老透了@44 " +
        "lengtoule=冷透了@44 liangtoule=亮透了@44 liangtoule=凉透了@44 lianmenghui=联盟会@44 mangtoule=忙透了@44 " +
        "mantoule=慢透了@44 nuantoule=暖透了@44 pangtoule=胖透了@44 pingbiaohui=评标会@44 pinjianhui=品鉴会@44 " +
        "qiangtoule=强透了@44 qianyuehui=签约会@44 qiatanhui=洽谈会@44 qingcanghui=清仓会@44 retoule=热透了@44 " +
        "ruantoule=软透了@44 ruotoule=弱透了@44 shaotoule=少透了@44 shaoxiandui=少先队@44 shenjishi=审计师@44 " +
        "shitoule=湿透了@44 shiyonghui=试用会@44 shoutoule=瘦透了@44 shuiwushi=税务师@44 tanpanzhuo=谈判桌@44 " +
        "temaihui=特卖会@44 tiyanhui=体验会@44 tongzhishu=通知书@44 toubiaohui=投标会@44 tuangouhui=团购会@44 " +
        "tuanzhibu=团支部@44 tuijiehui=推介会@44 wantoule=晚透了@44 xiantoule=闲透了@44 xiaofangyuan=消防员@44 " +
        "xiaotoule=小透了@44 xintoule=新透了@44 xitoule=细透了@44 xueshenghui=学生会@44 yantaohui=研讨会@44 yeweihui=业委会@44 " +
        "yingtoule=硬透了@44 zaotoule=早透了@44 zhaitoule=窄透了@44 zhanxiaohui=展销会@44 zhaobiaohui=招标会@44 " +
        "zhaoshanghui=招商会@44 zhidaoyuan=指导员@44 zhongbiaohui=中标会@44 zuotanhui=座谈会@44 biyezhengshu=毕业证书@44 " +
        "cishanzuzhi=慈善组织@44 fulianzuzhi=妇联组织@44 gonghuizuzhi=工会组织@44 gongyizuzhi=公益组织@44 " +
        "jieyezhengshu=结业证书@44 jinengzhengshu=技能证书@44 mofanzhengshu=模范证书@44 peixunzhengshu=培训证书@44 " +
        "qingnianzuzhi=青年组织@44 shanghuizuzhi=商会组织@44 shetuanzuzhi=社团组织@44 xianjinzhengshu=先进证书@44 " +
        "xiehuizuzhi=协会组织@44 xingyebangyang=行业榜样@44 xingyebaogao=行业报告@44 xingyebiaogan=行业标杆@44 " +
        "xingyebiaozhun=行业标准@44 xingyedashi=行业大师@44 xingyedianfan=行业典范@44 xingyediaocha=行业调查@44 " +
        "xingyediduan=行业低端@44 xingyedingjian=行业顶尖@44 xingyedongtai=行业动态@44 xingyefagui=行业法规@44 " +
        "xingyefenxi=行业分析@44 xingyegaoduan=行业高端@44 xingyegaoji=行业高级@44 xingyegugan=行业骨干@44 " +
        "xingyeguifan=行业规范@44 xingyeguize=行业规则@44 xingyeheima=行业黑马@44 xingyejichu=行业基础@44 " +
        "xingyejiechu=行业杰出@44 xingyejineng=行业技能@44 xingyejingyan=行业经验@44 xingyejingying=行业精英@44 " +
        "xingyejinjie=行业进阶@44 xingyekaimo=行业楷模@44 xingyelianmeng=行业联盟@44 xingyelingjun=行业领军@44 " +
        "xingyelingxian=行业领先@44 xingyelingxiu=行业领袖@44 xingyelongtou=行业龙头@44 xingyemofan=行业模范@44 " +
        "xingyeqiaochu=行业翘楚@44 xingyequanwei=行业权威@44 xingyerencai=行业人才@44 xingyerumen=行业入门@44 " +
        "xingyeshanghui=行业商会@44 xingyeshuju=行业数据@44 xingyetaidou=行业泰斗@44 xingyetongji=行业统计@44 " +
        "xingyexianfeng=行业先锋@44 xingyexianjin=行业先进@44 xingyexiehui=行业协会@44 xingyexinwen=行业新闻@44 " +
        "xingyexinxi=行业信息@44 xingyexinxiu=行业新秀@44 xingyeyanjiu=行业研究@44 xingyeyiliu=行业一流@44 " +
        "xingyeyouxiu=行业优秀@44 xingyezhengce=行业政策@44 xingyezhishi=行业知识@44 xingyezhongduan=行业中端@44 " +
        "xingyezhuanjia=行业专家@44 xingyezhuoyue=行业卓越@44 xingyezishen=行业资深@44 xingyezixun=行业资讯@44 " +
        "xingyezuzhi=行业组织@44 xueshengzuzhi=学生组织@44 xueweizhengshu=学位证书@44 youxiuzhengshu=优秀证书@44 " +
        "yuanzhuohuiyi=圆桌会议@44 zhiyezhengshu=职业证书@44 zigezhengshu=资格证书@44 baike=百科@43 baodian=包店@43 " +
        "baozhi=报纸@43 beibu=背部@43 biaodian=表店@43 biti=鼻涕@43 bizi=鼻子@43 bozi=脖子@43 changjing=场景@43 " +
        "changmian=场面@43 chejian=车间@43 cidian=词典@43 cundao=村道@43 dalu=大路@43 dangpu=当铺@43 dili=地理@43 " +
        "duzi=肚子@43 erduo=耳朵@43 fangxiang=方向@43 fenwei=氛围@43 fenzhong=分钟@43 ganshou=感受@43 ganxian=干线@43 " +
        "gaosu=高速@43 gebo=胳膊@43 gonglu=公路@43 gonglue=攻略@43 guangbo=广播@43 guanjie=关节@43 guocheng=过程@43 " +
        "guodao=国道@43 gutou=骨头@43 hangxian=航线@43 hanshui=汗水@43 haqian=哈欠@43 huamian=画面@43 huiyi=回忆@43 " +
        "hutong=胡同@43 huxi=呼吸@43 jiangtang=讲堂@43 jiangzuo=讲座@43 jianpang=肩膀@43 jianshi=见识@43 jiaocai=教材@43 " +
        "jiaodu=角度@43 jiaoxun=教训@43 jiaozhi=脚趾@43 jieduan=阶段@43 jiemao=睫毛@43 jindian=金店@43 jingli=经历@43 " +
        "jingtou=镜头@43 jingyan=经验@43 jirou=肌肉@43 jiyi=记忆@43 junshi=军事@43 kaochang=考场@43 keben=课本@43 " +
        "keji=科技@43 ketang=课堂@43 koushui=口水@43 kuangchang=矿场@43 linchang=林场@43 linong=里弄@43 lishi=历史@43 " +
        "lixiang=理想@43 loudao=楼道@43 luxian=路线@43 maibo=脉搏@43 meimao=眉毛@43 meishu=美术@43 mengxiang=梦想@43 " +
        "miaozhong=秒钟@43 muchang=牧场@43 mudi=目的@43 naozi=脑子@43 nianfen=年份@43 nongchang=农场@43 nongtang=弄堂@43 " +
        "penti=喷嚏@43 pifu=皮肤@43 qidai=期待@43 qifen=气氛@43 qingjing=情景@43 qingxing=情形@43 qingxu=情绪@43 " +
        "qiuchang=球场@43 qiwang=期望@43 quanshu=全书@43 qushi=趋势@43 rexian=热线@43 riqi=日期@43 saichang=赛场@43 " +
        "sanwen=散文@43 shangchang=商场@43 shengdao=省道@43 shenjing=神经@43 shetou=舌头@43 shidai=时代@43 shige=诗歌@43 " +
        "shijiao=视角@43 shike=时刻@43 shiqi=时期@43 shiye=视野@43 shoubi=手臂@43 shouce=手册@43 shouzhi=手指@43 " +
        "shuji=书籍@43 tielu=铁路@43 tiwen=体温@43 tiyu=体育@43 toufa=头发@43 waijiao=外交@43 weisheng=卫生@43 " +
        "wenming=文明@43 wenxue=文学@43 xiandao=县道@43 xiangdao=乡道@43 xiangzi=巷子@43 xiaolu=小路@43 xiaoshi=小时@43 " +
        "xiaoshuo=小说@43 xiedian=鞋店@43 xigai=膝盖@43 xiju=戏剧@43 xingshi=形势@43 xinqing=心情@43 xintiao=心跳@43 " +
        "xinzang=心脏@43 xiongbu=胸部@43 xueguan=血管@43 xueshi=学识@43 xuetang=血糖@43 xuewen=学问@43 xueya=血压@43 " +
        "xueye=血液@43 xuezhi=血脂@43 yachi=牙齿@43 yanjie=眼界@43 yanjing=眼睛@43 yanlei=眼泪@43 yinlou=银楼@43 " +
        "yinxiang=印象@43 yishu=艺术@43 yitu=意图@43 yiyuan=意愿@43 yuanwang=愿望@43 yuchang=渔场@43 zazhi=杂志@43 " +
        "zhengzhi=政治@43 zhifang=脂肪@43 zhijia=指甲@43 zhinan=指南@43 zhishi=知识@43 zhixian=支线@43 zhuangkuang=状况@43 " +
        "zhuangtai=状态@43 zhuanxian=专线@43 zidian=字典@43 zuiba=嘴巴@43 bangyangjiang=榜样奖@43 banjijiang=班级奖@43 " +
        "baozhuangxian=包装线@43 biangejiang=变革奖@43 bianlidian=便利店@43 biaobingjiang=标兵奖@43 biaoganjiang=标杆奖@43 " +
        "biyejiang=毕业奖@43 chuanchengjiang=传承奖@43 chuangxinjiang=创新奖@43 cunjijiang=村级奖@43 danbaizhi=蛋白质@43 " +
        "danguchun=胆固醇@43 dashijiang=大师奖@43 dianfanjiang=典范奖@43 diannaodian=电脑店@43 diantijian=电梯间@43 " +
        "dixiashi=地下室@43 fayangjiang=发扬奖@43 fengongsi=分公司@43 gerenjiang=个人奖@43 getihu=个体户@43 " +
        "gongxianjiang=贡献奖@43 guangdajiang=光大奖@43 guganjiang=骨干奖@43 guojiajiang=国家奖@43 guojijiang=国际奖@43 " +
        "heimajiang=黑马奖@43 hezuoshe=合作社@43 jiadiandian=家电店@43 jiajudian=家具店@43 jiancaidian=建材店@43 " +
        "jiancexian=检测线@43 jianshejiang=建设奖@43 jinbujiang=进步奖@43 jingyingjiang=精英奖@43 kaimojiang=楷模奖@43 " +
        "kaituojiang=开拓奖@43 kaobianjiang=考编奖@43 kaochajiang=考查奖@43 kaochangjiang=考场奖@43 kaoduanjiang=考段奖@43 " +
        "kaofenjiang=考分奖@43 kaogongjiang=考公奖@43 kaoguanjiang=考官奖@43 kaohejiang=考核奖@43 kaojijiang=考级奖@43 " +
        "kaojijiang=考绩奖@43 kaojiujiang=考究奖@43 kaojuanjiang=考卷奖@43 kaoliangjiang=考量奖@43 kaopingjiang=考评奖@43 " +
        "kaoshengjiang=考生奖@43 kaotijiang=考题奖@43 kaoweijiang=考位奖@43 kaoyanjiang=考研奖@43 kaoyanjiang=考验奖@43 " +
        "kaozhengjiang=考证奖@43 kefuxian=客服线@43 lingjunjiang=领军奖@43 liushuixian=流水线@43 longtoujiang=龙头奖@43 " +
        "loutijian=楼梯间@43 mendianjiang=门店奖@43 mofanjiang=模范奖@43 mugongsi=母公司@43 nianjijiang=年级奖@43 " +
        "qiaochujiang=翘楚奖@43 quanguojiang=全国奖@43 quanqiujiang=全球奖@43 quanweijiang=权威奖@43 qujijiang=区级奖@43 " +
        "quyujiang=区域奖@43 ruxuejiang=入学奖@43 shengchanxian=生产线@43 shengjijiang=省级奖@43 shengxuejiang=升学奖@43 " +
        "shijiejiang=世界奖@43 shijijiang=市级奖@43 shouhouxian=售后线@43 shouhujiang=守护奖@43 shumadian=数码店@43 " +
        "taidoujiang=泰斗奖@43 tingchegan=停车杆@43 tingchejia=停车架@43 tingcheka=停车卡@43 tingchelou=停车楼@43 " +
        "tingchepai=停车牌@43 tingchepeng=停车棚@43 tingchepiao=停车票@43 tingchesuo=停车锁@43 tingcheta=停车塔@43 " +
        "tingcheting=停车亭@43 tingchewei=停车位@43 tingchexian=停车线@43 tingchezheng=停车证@43 tuanduijiang=团队奖@43 " +
        "tuidongjiang=推动奖@43 weishengsu=维生素@43",
        "weixiuxian=维修线@43 wujindian=五金店@43 xianfengjiang=先锋奖@43 xianjijiang=县级奖@43 xianjinjiang=先进奖@43 " +
        "xiaojijiang=校级奖@43 xiaomaibu=小卖部@43 xiaoshoujiang=销售奖@43 xijijiang=系级奖@43 xinxiujiang=新秀奖@43 " +
        "xinyongshe=信用社@43 xuenianjiang=学年奖@43 xueqijiang=学期奖@43 yanjingdian=眼镜店@43 yinlingjiang=引领奖@43 " +
        "youxiujiang=优秀奖@43 yuanjijiang=院级奖@43 zahuodian=杂货店@43 zhenjijiang=镇级奖@43 zhijianxian=质检线@43 " +
        "zhuanjiajiang=专家奖@43 zhubaodian=珠宝店@43 zigongsi=子公司@43 zonggongsi=总公司@43 zuzhuangxian=组装线@43 " +
        "bangyangzhengshu=榜样证书@43 banjiagongsi=搬家公司@43 baoangongsi=保安公司@43 baojiegongsi=保洁公司@43 " +
        "baoxiangongsi=保险公司@43 baozhuanggongsi=包装公司@43 biaobingzhengshu=标兵证书@43 biaoganzhengshu=标杆证书@43 " +
        "canyingongsi=餐饮公司@43 cehuagongsi=策划公司@43 changpiangongsi=唱片公司@43 chuanmeigongsi=传媒公司@43 " +
        "chubangongsi=出版公司@43 danbaogongsi=担保公司@43 dashizhengshu=大师证书@43 dianfanzhengshu=典范证书@43 " +
        "dianqigongsi=电器公司@43 dianzigongsi=电子公司@43 dixiacheku=地下车库@43 duziqiye=独资企业@43 fangzhigongsi=纺织公司@43 " +
        "fuzhuanggongsi=服装公司@43 guanggaogongsi=广告公司@43 guganzhengshu=骨干证书@43 guoyouqiye=国有企业@43 " +
        "heimazhengshu=黑马证书@43 heziqiye=合资企业@43 huagonggongsi=化工公司@43 jiajugongsi=家具公司@43 " +
        "jiamenggongsi=加盟公司@43 jiancaigongsi=建材公司@43 jiazhenggongsi=家政公司@43 jijingongsi=基金公司@43 " +
        "jingyingzhengshu=精英证书@43 jituangongsi=集团公司@43 jiudiangongsi=酒店公司@43 jiuyegongsi=酒业公司@43 " +
        "jixiegongsi=机械公司@43 kaimozhengshu=楷模证书@43 kaozhengjiangzhang=考证奖章@43 kejigongsi=科技公司@43 " +
        "konggugongsi=控股公司@43 kuaidigongsi=快递公司@43 liansuogongsi=连锁公司@43 lingjunzhengshu=领军证书@43 " +
        "lingshougongsi=零售公司@43 longtouzhengshu=龙头证书@43 lvyougongsi=旅游公司@43 maoyigongsi=贸易公司@43 " +
        "minyingqiye=民营企业@43 neimaogongsi=内贸公司@43 pifagongsi=批发公司@43 pigegongsi=皮革公司@43 " +
        "qiaochuzhengshu=翘楚证书@43 quanweizhengshu=权威证书@43 ruanjiangongsi=软件公司@43 shangshigongsi=上市公司@43 " +
        "shejigongsi=设计公司@43 shipingongsi=食品公司@43 siyingqiye=私营企业@43 taidouzhengshu=泰斗证书@43 " +
        "touzigongsi=投资公司@43 waimaogongsi=外贸公司@43 waiziqiye=外资企业@43 wangluogongsi=网络公司@43 " +
        "wenhuagongsi=文化公司@43 wuliugongsi=物流公司@43 wuyegongsi=物业公司@43 xianfengzhengshu=先锋证书@43 " +
        "xiaoqudamen=小区大门@43 xiaoqulimian=小区里面@43 xiaoqumenkou=小区门口@43 xiaoquwaimian=小区外面@43 " +
        "xiaoshougongsi=销售公司@43 xieyegongsi=鞋业公司@43 xintuogongsi=信托公司@43 xinxiuzhengshu=新秀证书@43 " +
        "yancaogongsi=烟草公司@43 yingjiangongsi=硬件公司@43 yingshigongsi=影视公司@43 yingxiaogongsi=营销公司@43 " +
        "yinliaogongsi=饮料公司@43 yinshuagongsi=印刷公司@43 yiyaogongsi=医药公司@43 yulegongsi=娱乐公司@43 " +
        "yunshugongsi=运输公司@43 zhengquangongsi=证券公司@43 zhiyinggongsi=直营公司@43 zhuangshigongsi=装饰公司@43 " +
        "zhuangxiugongsi=装修公司@43 zhuanjiazhengshu=专家证书@43 zixungongsi=咨询公司@43 zulingongsi=租赁公司@43 " +
        "bandao=半岛@42 buti=步梯@42 caoyuan=草原@42 cechuang=侧窗@42 chache=叉车@42 chalu=岔路@42 changjie=长街@42 " +
        "chechuang=车窗@42 chedi=车底@42 cheding=车顶@42 chemen=车门@42 cheshen=车身@42 chetou=车头@42 chewei=车尾@42 " +
        "dajie=大街@42 daotan=导弹@42 daoyu=岛屿@42 dengta=灯塔@42 diaoche=吊车@42 dipan=底盘@42 diqiu=地球@42 " +
        "dongche=动车@42 doulu=陡路@42 duanjie=短街@42 fangche=房车@42 feichuan=飞船@42 feiting=飞艇@42 fudao=辅道@42 " +
        "futi=扶梯@42 gandao=干道@42 gangkou=港口@42 gangtie=钢铁@42 gaotie=高铁@42 gebi=戈壁@42 guache=挂车@42 gujie=古街@42 " +
        "haigang=海港@42 haiwan=海湾@42 haixia=海峡@42 handong=涵洞@42 houchuang=后窗@42 huandao=环岛@42 huati=滑梯@42 " +
        "huixing=彗星@42 huoche=货车@42 huoji=货机@42 huojian=火箭@42 huoxing=火星@42 hutong=互通@42 jiaoche=轿车@42 " +
        "jinxing=金星@42 kache=卡车@42 keji=客机@42 kuaiche=快车@42 kuanjie=宽街@42 laojie=老街@42 lijiao=立交@42 " +
        "liuxing=流星@42 lvzhou=绿洲@42 manche=慢车@42 matou=码头@42 muxing=木星@42 paoche=跑车@42 pinglu=平路@42 " +
        "podao=坡道@42 pubu=瀑布@42 pukuai=普快@42 pusu=普速@42 qiaoliang=桥梁@42 qiuqian=秋千@42 ruanwo=软卧@42 " +
        "ruanzuo=软座@42 saiche=赛车@42 senlin=森林@42 shache=刹车@42 shamo=沙漠@42 shuixing=水星@42 suidao=隧道@42 " +
        "tadiao=塔吊@42 tekuai=特快@42 tianchuang=天窗@42 tongtie=铜铁@42 tuoche=拖车@42 tuxing=土星@42 wanlu=弯路@42 " +
        "weixing=卫星@42 wopiao=卧票@42 wopu=卧铺@42 wuzuo=无座@42 xiangdao=巷道@42 xiaojie=小街@42 xingqiu=星球@42 " +
        "xingtuan=星团@42 xingxi=星系@42 xingyun=星云@42 xinjie=新街@42 yeshi=夜市@42 yindao=引道@42 yingwo=硬卧@42 " +
        "yingzuo=硬座@42 youmen=油门@42 yuanpan=圆盘@42 yunshi=陨石@42 yuzhou=宇宙@42 zadao=匝道@42 zhaijie=窄街@42 " +
        "zhanpiao=站票@42 zhida=直达@42 zhidao=支道@42 zhilu=直路@42 zhuanpan=转盘@42 zhudao=主道@42 zuopiao=坐票@42 " +
        "zuoyi=座椅@42 anquandai=安全带@42 biansuxiang=变速箱@42 bohejin=铂合金@42 buxingjie=步行街@42 changpengban=敞篷版@42 " +
        "changpengche=敞篷车@42 chaochedao=超车道@42 dabache=大巴车@42 daohangyi=导航仪@42 dongchezu=动车组@42 ehejin=锇合金@42 " +
        "fadongji=发动机@42 fangxiangpan=方向盘@42 fanhejin=钒合金@42 fanqianji=反潜机@42 gaohejin=锆合金@42 " +
        "gaojiaqiao=高架桥@42 gehejin=铬合金@42 gongjiaoche=公交车@42 guhejin=钴合金@42 guoshanche=过山车@42 " +
        "haidaochuan=海盗船@42 haiwangxing=海王星@42 hongzhaji=轰炸机@42 huaxiangji=滑翔机@42 jiaolianji=教练机@42 " +
        "jiaopaoban=轿跑版@42 jiayouji=加油机@42 jingjicang=经济舱@42 jinhejin=金合金@42 jiuyuanji=救援机@42 " +
        "kadingche=卡丁车@42 kongjianzhan=空间站@42 kuaichedao=快车道@42 kuangwuzhi=矿物质@42 laihejin=铼合金@42 " +
        "liangxiangche=两厢车@42 liezhuangban=猎装版@42 liheqi=离合器@42 lijiaoqiao=立交桥@42 lvhejin=铝合金@42 " +
        "lvxingban=旅行版@42 lvxingche=旅行车@42 manchedao=慢车道@42 meihejin=镁合金@42 meishijie=美食街@42 " +
        "mianbaoche=面包车@42 mingwangxing=冥王星@42 motianlun=摩天轮@42 muhejin=钼合金@42 niehejin=镍合金@42 nihejin=铌合金@42 " +
        "pengpengche=碰碰车@42 pikache=皮卡车@42 qiaoqiaoban=跷跷板@42 qizhongji=起重机@42 renxingdao=人行道@42 " +
        "reqiqiu=热气球@42 ruandingban=软顶版@42 sanxiangche=三厢车@42 shangwucang=商务舱@42 shangwuche=商务车@42 " +
        "shangyejie=商业街@42 shengjiangji=升降机@42 shuangmenche=双门车@42 simenche=四门车@42 taihejin=钛合金@42 " +
        "taiyangxi=太阳系@42 tanhejin=钽合金@42 tianwangxing=天王星@42 tonghejin=铜合金@42 toudengcang=头等舱@42 " +
        "tuituji=推土机@42 wajueji=挖掘机@42 wuhejin=钨合金@42 wurenji=无人机@42 xianbeiche=掀背车@42 xiaobache=小巴车@42 " +
        "xiaochijie=小吃街@42 xiaoxingxing=小行星@42 xingchedao=行车道@42 xinhejin=锌合金@42 xunluoji=巡逻机@42 " +
        "yaluji=压路机@42 yibiaopan=仪表盘@42 yihejin=铱合金@42 yingdingban=硬顶版@42 yinhejin=银合金@42 yinhexi=银河系@42 " +
        "yueyeche=越野车@42 yujingji=预警机@42 yunshuji=运输机@42 zhandouji=战斗机@42 zhenchaji=侦察机@42 zhishengji=直升机@42 " +
        "zhongbache=中巴车@42 zhongkongtai=中控台@42 zhuangzaiji=装载机@42 anquanqinang=安全气囊@42 banjiashichang=搬家市场@42 " +
        "baoanshichang=保安市场@42 baojieshichang=保洁市场@42 baoxianshichang=保险市场@42 baozhuangshichang=包装市场@42 " +
        "canyinshichang=餐饮市场@42 caoyuandaolu=草原道路@42 cehuashichang=策划市场@42 changpianshichang=唱片市场@42 " +
        "changtongluduan=畅通路段@42 chejianshichang=车间市场@42 chekushichang=车库市场@42 chengjilieche=城际列车@42 " +
        "chengshidaolu=城市道路@42 chezaibaijian=车载摆件@42 chezaibeizi=车载被子@42 chezaibingxiang=车载冰箱@42 " +
        "chezaichuangdian=车载床垫@42 chezaichuanglian=车载窗帘@42 chezaididian=车载地垫@42 chezaiguajian=车载挂件@42 " +
        "chezaijiaodian=车载脚垫@42 chezaikaodian=车载靠垫@42 chezaikuaichong=车载快充@42 chezaimanchong=车载慢充@42 " +
        "chezaimaojin=车载毛巾@42 chezaishijin=车载湿巾@42 chezaishuidai=车载睡袋@42 chezaitanzi=车载毯子@42 " +
        "chezaitianxian=车载天线@42 chezaitouzhen=车载头枕@42 chezaixiangshui=车载香水@42 chezaiyaokao=车载腰靠@42 " +
        "chezaiyinxiang=车载音响@42 chezaiyugua=车载雨刮@42 chezaiyumei=车载雨眉@42 chezaizhangpeng=车载帐篷@42 " +
        "chezaizhentou=车载枕头@42 chezaizhijin=车载纸巾@42 chezaizuodian=车载坐垫@42 chubanshichang=出版市场@42 " +
        "cundaoluduan=村道路段@42 cundaoshichang=村道市场@42 dalushichang=大路市场@42 danguilieche=单轨列车@42 " +
        "daocheleida=倒车雷达@42 daocheyingxiang=倒车影像@42 diannaoshichang=电脑市场@42 diantishichang=电梯市场@42 " +
        "dingzilukou=丁字路口@42 ditielieche=地铁列车@42 dixiatongdao=地下通道@42 doupodaolu=陡坡道路@42 duzishichang=独资市场@42 " +
        "ershoushichang=二手市场@42 ganxianshichang=干线市场@42 gaosuluduan=高速路段@42 gaosushichang=高速市场@42 " +
        "gaoyuandaolu=高原道路@42 gebidaolu=戈壁道路@42 getishichang=个体市场@42 gongchangshichang=工厂市场@42 " +
        "gonglushichang=公路市场@42 gongwufeiji=公务飞机@42 guodaoluduan=国道路段@42 guodaoshichang=国道市场@42 " +
        "guojietianqiao=过街天桥@42 guoyoushichang=国有市场@42 gupiaoshichang=股票市场@42 guwanshichang=古玩市场@42 " +
        "haiandaolu=海岸道路@42 haidaodaolu=海岛道路@42 hangxianshichang=航线市场@42 heandaolu=河岸道路@42 " +
        "hezishichang=合资市场@42 huangjinshichang=黄金市场@42 huaniaoshichang=花鸟市场@42 huanpodaolu=缓坡道路@42 " +
        "huobishichang=货币市场@42 hutongshichang=胡同市场@42 jiadianshichang=家电市场@42 jiajushichang=家具市场@42 " +
        "jiamengshichang=加盟市场@42 jiancaishichang=建材市场@42 jiangandaolu=江岸道路@42 jiazhengshichang=家政市场@42 " +
        "jidongchedao=机动车道@42 jiedaoshichang=街道市场@42 jijinshichang=基金市场@42 jinrongshichang=金融市场@42 " +
        "jishushichang=技术市场@42 jituanshichang=集团市场@42 jiudianshichang=酒店市场@42 konggushichang=控股市场@42 " +
        "kuaidishichang=快递市场@42 kuangchangshichang=矿场市场@42 liansuoshichang=连锁市场@42 linchangshichang=林场市场@42 " +
        "lingshoushichang=零售市场@42 linongshichang=里弄市场@42 loudaoshichang=楼道市场@42 loutishichang=楼梯市场@42 " +
        "luxianshichang=路线市场@42 lvyoushichang=旅游市场@42 malushichang=马路市场@42 maoyishichang=贸易市场@42 " +
        "minyingshichang=民营市场@42 muchangshichang=牧场市场@42 neimaoshichang=内贸市场@42 nongchangshichang=农场市场@42 " +
        "nongmaoshichang=农贸市场@42 nongtangshichang=弄堂市场@42 nongyongfeiji=农用飞机@42 pendidaolu=盆地道路@42 " +
        "pifashichang=批发市场@42 pingyuandaolu=平原道路@42 podaoluduan=坡道路段@42 pubudaolu=瀑布道路@42 qiaobidaolu=峭壁道路@42",
        "qiaoliangluduan=桥梁路段@42 qicheshichang=汽车市场@42 qihuoshichang=期货市场@42 qingguilieche=轻轨列车@42 " +
        "qiulingdaolu=丘陵道路@42 quanandaolu=泉岸道路@42 quanjingtianchuang=全景天窗@42 rencaishichang=人才市场@42 " +
        "renxingtianqiao=人行天桥@42 rexianshichang=热线市场@42 senlindaolu=森林道路@42 shamodaolu=沙漠道路@42 " +
        "shangshishichang=上市市场@42 shangwufeiji=商务飞机@42 shanqudaolu=山区道路@42 shejishichang=设计市场@42 " +
        "shengdaoluduan=省道路段@42 shengdaoshichang=省道市场@42 shigongluduan=施工路段@42 shiguluduan=事故路段@42 " +
        "shijiaolieche=市郊列车@42 shizilukou=十字路口@42 shoujishichang=手机市场@42 shuichanshichang=水产市场@42 " +
        "sirenfeiji=私人飞机@42 siyingshichang=私营市场@42 suidaoluduan=隧道路段@42 tekuailieche=特快列车@42 " +
        "tekuaizhida=特快直达@42 tiaozaoshichang=跳蚤市场@42 tielushichang=铁路市场@42 waihuishichang=外汇市场@42 " +
        "waimaoshichang=外贸市场@42 waizishichang=外资市场@42 wandaoluduan=弯道路段@42 weiliangyuansu=微量元素@42 " +
        "weixianluduan=危险路段@42 wuguidianche=无轨电车@42 wuliushichang=物流市场@42 wuyeshichang=物业市场@42 " +
        "xiagudaolu=峡谷道路@42 xiandaoluduan=县道路段@42 xiandaoshichang=县道市场@42 xiangcundaolu=乡村道路@42 " +
        "xiangdaoluduan=乡道路段@42 xiangdaoshichang=乡道市场@42 xiangzishichang=巷子市场@42 xiaofangfeiji=消防飞机@42 " +
        "xiaolushichang=小路市场@42 xiaoqushichang=小区市场@42 xiaoshoushichang=销售市场@42 xinxishichang=信息市场@42 " +
        "xuanyadaolu=悬崖道路@42 xuanzhuanmuma=旋转木马@42 yingjichedao=应急车道@42 yingshishichang=影视市场@42 " +
        "yingxiaoshichang=营销市场@42 yinshuashichang=印刷市场@42 yongduluduan=拥堵路段@42 youguidianche=有轨电车@42 " +
        "yuchangshichang=渔场市场@42 yuleshichang=娱乐市场@42 yundongfeiji=运动飞机@42 yunshushichang=运输市场@42 " +
        "zhaiquanshichang=债券市场@42 zhidalieche=直达列车@42 zhixianshichang=支线市场@42 zhiyingshichang=直营市场@42 " +
        "zhuangshishichang=装饰市场@42 zhuangxiushichang=装修市场@42 zhuanxianshichang=专线市场@42 " +
        "zhuanyeshichang=专业市场@42 zibenshichang=资本市场@42 zixingchedao=自行车道@42 zongheshichang=综合市场@42",
    ]

    /// 英文联想词（前缀匹配）。
    static let englishWords: [String] = [
        "the", "and", "you", "that", "with", "have", "this", "will",
        "your", "from", "they", "know", "want", "been", "good", "much",
        "some", "time", "very", "when", "come", "here", "just", "like",
        "long", "make", "many", "more", "only", "over", "such", "take",
        "than", "them", "well", "were", "hello", "thanks", "thank", "please",
        "sorry", "yes", "ok", "okay", "today", "tomorrow", "morning", "night",
        "phone", "price", "honor", "store", "great", "love", "happy", "birthday",
        "welcome", "bye", "about", "after", "again", "also", "because", "before",
        "being", "below", "between", "both", "business", "buy", "call", "can",
        "change", "check", "china", "chinese", "city", "close", "color", "company",
        "computer", "could", "country", "customer", "day", "delivery", "different", "discount",
        "do", "does", "done", "down", "each", "early", "easy", "even",
        "every", "example", "family", "fast", "feel", "find", "first", "for",
        "free", "friend", "full", "get", "give", "go", "going", "got",
        "group", "help", "home", "how", "however", "important", "in", "information",
        "into", "is", "it", "keep", "kind", "last", "later", "leave",
        "left", "let", "life", "little", "look", "looking", "made", "man",
        "market", "may", "me", "mean", "message", "might", "money", "month",
        "most", "must", "my", "name", "need", "never", "new", "next",
        "no", "not", "now", "number", "of", "off", "offer", "office",
        "often", "old", "on", "one", "online", "open", "order", "other",
        "our", "out", "own", "part", "pay", "payment", "people", "photo",
        "place", "point", "problem", "product", "program", "public", "put", "quality",
        "question", "quick", "really", "receive", "right", "room", "same", "say",
        "school", "see", "sell", "send", "service", "set", "she", "should",
        "show", "small", "so", "something", "soon", "still", "stock", "support",
        "sure", "system", "talk", "tell", "their", "then", "there", "these",
        "thing", "think", "those", "though", "thought", "three", "through", "to",
        "together", "too", "try", "turn", "two", "under", "until", "up",
        "us", "use", "video", "wait", "was", "way", "we", "week",
        "what", "where", "which", "while", "who", "why", "without", "woman",
        "work", "world", "would", "write", "year", "yet", "young", "address",
        "apple", "battery", "camera", "charge", "charger", "display", "memory", "model",
        "screen", "shipping", "storage", "warranty", "wechat", "wifi", "beautiful", "careful",
        "cheaper", "expensive", "original", "perfect", "popular", "powerful", "remember", "special",
        "useful",
    ]

    static let englishWordSet: Set<String> =
        Set(englishWords)

    /// 按笔画数找字（手写面板候选，常用字子集）。找字（手写面板候选，常用字子集）。找字（手写面板候选，常用字子集）。找字（手写面板候选，常用字子集）。找字（手写面板候选，常用字子集）。
    static let byStrokeCount: [Int: String] = [
        1: "一乙",
        2: "二十人入八九力刀又了乃",
        3: "三上下大小山川千女马飞习亿",
        4: "王天中五六月日水火木手毛长",
        5: "生正电白田目四石龙平出东乐",
        6: "年有在地行老米西光同全会多",
        7: "我来里时没说走车进还远运连",
        8: "国金明知和法学实定点画直单",
        9: "前重面要看美星是音南点活客",
        10: "高家真原爱党海容通能消部",
        11: "理第常做商望深清情接强雪",
        12: "最道喜短程湖就登黑智然超",
        13: "新想意感路福蓝群数照解话",
        14: "歌管需精荣端算疑慢模",
        15: "德影横题靠增播暴潮鞋颜",
        16: "器醒整融糖激避壁输耀",
        17: "繁赢戴霞霜覆藏爵嚎",
        18: "翻疆覆藤鹰",
        19: "疆攀爆",
        20: "耀魔警",
    ]
}
