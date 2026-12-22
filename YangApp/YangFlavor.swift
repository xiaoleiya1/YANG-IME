import Foundation

/// 8.0 split: one codebase, eight apps. The flavor is baked
/// into each target's Info.plist (YANGAppFlavor) and locks the
/// shell to its own page, URL scheme and update channel.
/// full = the original all-in-one YANG (com.yang.workbench).
enum YangFlavor: String {
    case full, keyboard, cloud, remote, honor
    case accounting, notify, admin

    static var current: YangFlavor {
        let raw = Bundle.main.infoDictionary?["YANGAppFlavor"]
            as? String ?? "full"
        return YangFlavor(rawValue: raw) ?? .full
    }

    var isFull: Bool { self == .full }

    /// Product name of this app (8.1: each single is its
    /// own product, not a locked page of the full app).
    var displayName: String {
        switch self {
        case .full: return "YANG"
        case .keyboard: return "YANG输入法"
        case .cloud: return "云空间"
        case .remote: return "YANG控制端"
        case .honor: return "荣耀工作台"
        case .accounting: return "记账"
        case .notify: return "通知"
        case .admin: return "后台"
        }
    }

    /// Settings sheet title: full keeps plain 设置， each
    /// single names its own product （云空间设置等）.
    var settingsTitle: String {
        isFull ? "设置" : displayName + "设置"
    }

    /// Each single app owns its scheme so installs never fight
    /// over yang:// (full keeps yang:// for old pushes/widgets).
    var scheme: String {
        switch self {
        case .full: return "yang"
        case .keyboard: return "yangkeyboard"
        case .cloud: return "yangcloud"
        case .remote: return "yangremote"
        case .honor: return "yanghonor"
        case .accounting: return "yangaccounting"
        case .notify: return "yangnotify"
        case .admin: return "yangadmin"
        }
    }

    func url(_ host: String) -> URL {
        URL(string: "\(scheme)://\(host)")!
    }

    /// In-app update channel; server JSON shape matches the
    /// existing /api/update/ios payload (version/url/md5/size).
    var updatePath: String {
        isFull ? "/api/update/ios"
               : "/api/update/ios-\(rawValue)"
    }

    var ipaFileName: String {
        switch self {
        case .full: return "YangApp.ipa"
        case .keyboard: return "YangKeyboardApp.ipa"
        case .cloud: return "YangCloud.ipa"
        case .remote: return "YangRemoteApp.ipa"
        case .honor: return "YangHonor.ipa"
        case .accounting: return "YangAccounting.ipa"
        case .notify: return "YangNotify.ipa"
        case .admin: return "YangAdmin.ipa"
        }
    }
}
