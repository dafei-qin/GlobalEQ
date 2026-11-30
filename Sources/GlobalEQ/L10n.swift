import Foundation

/// UI language. `.system` follows the first preferred language of macOS.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, zh

    var id: String { rawValue }

    /// Language names are shown in their own language, except "Auto".
    var displayName: String {
        switch self {
        case .system: return T("Auto (System)")
        case .en: return "English"
        case .zh: return "简体中文"
        }
    }
}

/// Lightweight runtime localization. English strings are the keys, so a missing
/// translation simply falls back to English. Switching language takes effect immediately.
enum L10n {
    static let defaultsKey = "language"

    static var language: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    static var isChinese: Bool {
        switch language {
        case .zh: return true
        case .en: return false
        case .system: return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
        }
    }

    static func translate(_ english: String) -> String {
        isChinese ? (zhHans[english] ?? english) : english
    }

    private static let zhHans: [String: String] = [
        // Main window
        "Equalizer": "均衡器",
        "App Volume": "应用音量",
        "Turn the system-wide equalizer on or off (app volumes are unaffected)": "开启或关闭全局均衡器（不影响应用音量）",
        "Idle (system audio passes through untouched)": "空闲（系统声音原样直通）",
        "Processing → %@": "正在处理 → %@",
        " (EQ off, app volumes only)": "（均衡器已关闭，仅调节应用音量）",
        "Preset": "预设",
        "Built-in": "内置预设",
        "My Presets": "我的预设",
        "Delete My Preset": "删除我的预设",
        "Preset name": "预设名称",
        "Save": "保存",
        "Cancel": "取消",
        "Save as Preset…": "另存为预设…",
        "Reset": "重置",
        "Preamp": "前级",
        "Output": "输出",
        "System Default Output": "系统默认输出",
        "Language": "语言",
        "Auto (System)": "自动（跟随系统）",
        "Launch at Login": "开机启动",
        "Audio Capture Permission…": "系统录音权限…",
        "If there is no sound, allow GlobalEQ in Privacy & Security › Screen & System Audio Recording":
            "如果没有声音，请在「隐私与安全性 › 录屏与系统录音」中允许 GlobalEQ",
        "Double-click a slider to reset it": "双击推子可归零",
        "Quit": "退出",

        // App volume
        "Settings are remembered per app and reapplied automatically. Above 100% boosts the signal.":
            "每个应用的设置都会被记住并自动恢复，超过 100% 为放大。",
        "Reset All to 100%": "全部恢复 100%",
        "No apps are playing audio": "当前没有应用在播放声音",
        "Apps show up here once they play sound": "应用发出声音后会出现在这里",
        "Playing": "正在播放",
        "Running": "运行中",
        "Not running": "未运行",
        "Remembered": "已记忆",
        "Mute": "静音",
        "Unmute": "取消静音",
        "Muted": "静音",
        "Reset to 100% and forget this app's setting": "恢复 100% 并忘记该应用的设置",
        "System Sounds": "系统提示音",
        "Web Content (WebKit)": "网页内容（WebKit）",

        // Menus
        "About GlobalEQ": "关于 GlobalEQ",
        "Hide GlobalEQ": "隐藏 GlobalEQ",
        "Quit GlobalEQ": "退出 GlobalEQ",
        "Edit": "编辑",
        "Cut": "剪切",
        "Copy": "拷贝",
        "Paste": "粘贴",
        "Select All": "全选",
        "Window": "窗口",
        "Close": "关闭",
        "Minimize": "最小化",
        "Open Equalizer": "打开均衡器",
        "App Volume…": "应用音量…",
        "Enable Equalizer": "启用均衡器",
        "Preset: %@": "预设：%@",

        // Presets
        "Flat": "平直",
        "Custom": "自定义",
        "Bass Booster": "低音增强",
        "Bass Reducer": "低音减弱",
        "Treble Booster": "高音增强",
        "Treble Reducer": "高音减弱",
        "Vocal Booster": "人声增强",
        "Loudness": "响度",
        "Pop": "流行",
        "Rock": "摇滚",
        "Jazz": "爵士",
        "Classical": "古典",
        "Electronic": "电子",
        "Hip-Hop": "嘻哈",
        "R&B": "R&B",
        "Dance": "舞曲",
        "Acoustic": "原声",
        "Laptop Speakers": "笔记本扬声器",
        "Late Night": "深夜模式",

        // Errors
        "Failed to create system audio tap": "创建系统音频捕获失败",
        "No available output device": "没有可用的输出设备",
        "Unable to locate this process in Core Audio": "无法在 Core Audio 中找到本进程",
        "Failed to create aggregate device": "创建聚合设备失败",
        "Failed to create audio callback": "创建音频回调失败",
        "Failed to start audio device": "启动音频设备失败",
        "Failed to read audio property": "读取音频属性失败",
        "Failed to update Launch at Login: %@": "设置开机启动失败：%@",
    ]
}

/// Translate an English UI string into the current language.
func T(_ english: String) -> String { L10n.translate(english) }

/// Translate a format string (e.g. "Preset: %@") and fill in its arguments.
func T(_ english: String, _ args: CVarArg...) -> String {
    String(format: L10n.translate(english), arguments: args)
}
