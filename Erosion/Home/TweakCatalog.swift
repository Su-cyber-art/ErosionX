// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

// Raw values are stored in ErosionX.tweaks.pinned.v1.
nonisolated enum TweakItemID: String, CaseIterable, Identifiable, Hashable {
    case posterBoard, passcodeTheme, liquidGlass, customIcons, homeOrganizer, statusBar, settingsTransfer, dialerKeypad
    case airdrop, callToneSilence, watchPairing, proCamera, systemTweaks
    case launchImages, walletCard, appBadges, carPlayWallpaper, customRingtones, appNotificationSounds, appGroupHub
    case unifiedBackups, appDataBackup, cacheCleaner, adCacheBlocker
    case powerTelemetry, crashDiagnostics, aiGatewayDiagnostics, voiceMemosAI
    case mobileGestalt, sandboxTokens, configSupervision, fileOperations, agentBridge

    var id: String { rawValue }
}

nonisolated enum TweakCategoryID: String, CaseIterable, Identifiable, Hashable {
    case appearance, system, apps, backupsAndClean, diagnostics, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: Bi("外观与个性化", "Appearance")
        case .system: Bi("系统功能", "System Features")
        case .apps: Bi("应用与服务", "Apps & Services")
        case .backupsAndClean: Bi("备份与清理", "Backups & Cleanup")
        case .diagnostics: Bi("设备诊断", "Diagnostics")
        case .advanced: Bi("高级工具", "Advanced Tools")
        }
    }

    var subtitle: String {
        switch self {
        case .appearance: Bi("锁屏、桌面、状态栏与液态玻璃", "Lock Screen, icons, status bar and Liquid Glass")
        case .system: Bi("相机、隔空投送、手表与系统偏好", "Camera, AirDrop, Watch and preferences")
        case .apps: Bi("钱包、车载、角标与通知铃声", "Wallet, CarPlay, badges and sounds")
        case .backupsAndClean: Bi("备份还原、应用存档与缓存清理", "Restore backups, manage saves and clear caches")
        case .diagnostics: Bi("电池、温控、崩溃日志与 AI 体检", "Battery, thermals, crash logs and AI checks")
        case .advanced: Bi("Mac 联机读写桥、MobileGestalt、配置与文件操作", "Mac Agent Bridge, MobileGestalt, profiles and file operations")
        }
    }

    var symbol: String {
        switch self {
        case .appearance: "paintbrush.fill"
        case .system: "switch.2"
        case .apps: "square.grid.2x2.fill"
        case .backupsAndClean: "externaldrive.fill"
        case .diagnostics: "waveform.path.ecg"
        case .advanced: "cpu.fill"
        }
    }

    @MainActor var tint: Color {
        switch self {
        case .appearance: .indigo
        case .system: .accentColor
        case .apps: .blue
        case .backupsAndClean: .green
        case .diagnostics: .teal
        case .advanced: .gray
        }
    }
}

struct TweakItemSpec: Identifiable {
    let id: TweakItemID
    let category: TweakCategoryID
    let symbol: String
    let tint: Color
    let title: String
    let shortTitle: String
    let subtitle: String
    let keywords: String
}

struct TweakCatalog {
    // Rebuilt with the localized view hierarchy when the app language changes.
    let items: [TweakItemSpec]

    init() {
        items = Self.allItems.filter { $0.id != .mobileGestalt || mgSupported() || weOnADebugBuild }
    }

    func items(in category: TweakCategoryID) -> [TweakItemSpec] {
        items.filter { $0.category == category }
    }

    func search(_ query: String) -> [TweakItemSpec] {
        items.filter { item in
            item.title.localizedCaseInsensitiveContains(query)
                || item.shortTitle.localizedCaseInsensitiveContains(query)
                || item.subtitle.localizedCaseInsensitiveContains(query)
                || item.keywords.localizedCaseInsensitiveContains(query)
                || item.category.title.localizedCaseInsensitiveContains(query)
        }
    }

    private static var allItems: [TweakItemSpec] {
        [
            // appearance
            TweakItemSpec(
                id: .posterBoard,
                category: .appearance,
                symbol: "photo.on.rectangle.angled",
                tint: .indigo,
                title: Bi("自定义锁屏壁纸", "Lock Screen Wallpapers"),
                shortTitle: Bi("锁屏动态壁纸", "Wallpapers"),
                subtitle: Bi("导入 .tendies 壁纸包或将相册视频直转 30fps 动态壁纸", "Import .tendies or convert Photos videos to 30fps wallpapers"),
                keywords: "posterboard wallpaper video caml tendies 锁屏 动态 视频 壁纸"
            ),
            TweakItemSpec(
                id: .passcodeTheme,
                category: .appearance,
                symbol: "circle.grid.3x3.fill",
                tint: .purple,
                title: Bi("锁屏密码按键主题", "Passcode Key Theme"),
                shortTitle: Bi("密码键主题", "Passcode"),
                subtitle: Bi("导入 .passthm / ZIP 替换真锁屏 0–9 解锁数字圆键图案", "Import .passthm / ZIP artwork for 0–9 Lock Screen keys"),
                keywords: "passcode passthm telephonyui 锁屏 密码 按键 主题"
            ),
            TweakItemSpec(
                id: .liquidGlass,
                category: .appearance,
                symbol: "drop.halffull",
                tint: .cyan,
                title: Bi("液态玻璃精细调节", "Liquid Glass"),
                shortTitle: Bi("液态玻璃", "Liquid Glass"),
                subtitle: Bi("实时动态预览、去透明黑影、分区去亮边与老应用强制启用", "Live preview, clear shadow, rim highlights & legacy apps"),
                keywords: "liquid glass solarium dock 液态玻璃 毛玻璃 亮边 黑影 折射"
            ),
            TweakItemSpec(
                id: .customIcons,
                category: .appearance,
                symbol: "apps.iphone",
                tint: .pink,
                title: Bi("自定义桌面应用图标", "Custom App Icons"),
                shortTitle: Bi("桌面换图标", "App Icons"),
                subtitle: Bi("免跳横幅原地替换桌面图标并自动隐藏原应用图标", "Replace Home Screen icons in-place & auto-hide originals"),
                keywords: "icon webclip theme 桌面 应用 图标 美化 主题"
            ),
            TweakItemSpec(
                id: .homeOrganizer,
                category: .appearance,
                symbol: "sparkles.rectangle.stack",
                tint: .mint,
                title: Bi("AI 桌面图标整理与快照", "AI Home Organizer"),
                shortTitle: Bi("桌面整理", "Organizer"),
                subtitle: Bi("桌面布局快照备份还原与 AI 智能自动归类文件夹", "Home Screen layout snapshots & AI folder grouping"),
                keywords: "home organizer layout iconstate 桌面 整理 布局 快照 文件夹"
            ),
            TweakItemSpec(
                id: .statusBar,
                category: .appearance,
                symbol: "cellularbars",
                tint: .blue,
                title: Bi("状态栏深度定制", "Status Bar Overrides"),
                shortTitle: Bi("状态栏", "Status Bar"),
                subtitle: Bi("双卡运营商文字、5GA/卫星标、信号电量与隐藏 VPN 等图标", "Dual-SIM carrier, 5GA/satellite, bars & hide VPN/system icons"),
                keywords: "statusbar carrier 5g 5ga vpn battery 状态栏定制 运营商 信号 图标 隐藏"
            ),
            TweakItemSpec(
                id: .settingsTransfer,
                category: .appearance,
                symbol: "arrow.left.arrow.right.square.fill",
                tint: .indigo,
                title: Bi("状态栏预设导入与导出", "Presets & Settings Transfer"),
                shortTitle: Bi("预设导入导出", "Presets"),
                subtitle: Bi("将状态栏配置与预设打包为 JSON 文件备份或跨设备分享", "Import or export Status Bar configurations & presets"),
                keywords: "preset json export import 状态栏 预设 导入 导出"
            ),
            TweakItemSpec(
                id: .dialerKeypad,
                category: .appearance,
                symbol: "phone.fill",
                tint: .green,
                title: Bi("电话拨号键盘美化", "Phone Dialer Keypad"),
                shortTitle: Bi("拨号盘美化", "Dialer Keypad"),
                subtitle: Bi("自定义系统「电话」应用内的拨号数字按键贴图与主题", "Customize keypad button artwork inside the Phone app"),
                keywords: "phone keypad dialer 电话 拨号 键盘"
            ),

            // system
            TweakItemSpec(
                id: .airdrop,
                category: .system,
                symbol: "dot.radiowaves.left.and.right",
                tint: .blue,
                title: Bi("隔空投送永久所有人", "AirDrop Permanent Everyone"),
                shortTitle: Bi("隔空投送", "AirDrop"),
                subtitle: Bi("解除 10 分钟自动退回限制，点应用当场秒生效（国行通用）", "Remove 10-minute Everyone timeout instantly without respring"),
                keywords: "airdrop sharingd everyone 10分钟 隔空投送破限 所有人"
            ),
            TweakItemSpec(
                id: .callToneSilence,
                category: .system,
                symbol: "waveform.slash",
                tint: .red,
                title: Bi("通话录音提示音静音", "Silence Call Recording Tones"),
                shortTitle: Bi("通话录音静音", "Call Silence"),
                subtitle: Bi("静音通话录音开始与结束提示音，支持防覆盖文件锁与还原", "Silence call recording disclosure tones with lock & restore"),
                keywords: "call recording tone silence airbeep 通话 录音 提示音 静音"
            ),
            TweakItemSpec(
                id: .watchPairing,
                category: .system,
                symbol: "applewatch.radiowaves.left.and.right",
                tint: .orange,
                title: Bi("Apple Watch 跨版配对", "Watch Cross-Version Pairing"),
                shortTitle: Bi("手表跨版配对", "Watch Pairing"),
                subtitle: Bi("双向解除 NanoRegistry 限制：低系统配新表或高系统配老表", "Pair newer watchOS without updating iOS or revive legacy Watches"),
                keywords: "apple watch pairing nanoregistry 手表 跨版本 配对"
            ),
            TweakItemSpec(
                id: .proCamera,
                category: .system,
                symbol: "camera.aperture",
                tint: .yellow,
                title: Bi("原生相机隐藏专业功能", "Hidden Pro Camera Switches"),
                shortTitle: Bi("相机专业开关", "Pro Camera"),
                subtitle: Bi("开启实时直方图、长焦画中画、快门白平衡常驻与前后双摄录像", "Live histogram, telephoto PIP, pro indicators & dual video"),
                keywords: "camera histogram pip dual video 相机 直方图 画中画 双摄 快门"
            ),
            TweakItemSpec(
                id: .systemTweaks,
                category: .system,
                symbol: "slider.horizontal.3",
                tint: .purple,
                title: Bi("系统全局隐藏偏好（80+ 项）", "System Hidden Tweaks (80+)"),
                shortTitle: Bi("系统隐藏开关", "System Tweaks"),
                subtitle: Bi("时间秒数、外接高刷 VRR、Metal FPS 浮窗、操作按钮与低电免打扰", "Time seconds, external VRR, Metal HUD, Action Button & more"),
                keywords: "preferences springboard metal fps hud vrr safari 时间 秒数 高刷 低电量 横屏"
            ),

            // apps
            TweakItemSpec(
                id: .launchImages,
                category: .apps,
                symbol: "iphone.sizes",
                tint: .blue,
                title: Bi("应用启动图定制", "App Launch Images"),
                shortTitle: Bi("应用启动图", "Launch Image"),
                subtitle: Bi("预览导出原尺寸 SplashBoard 启动画面或替换为相册图片", "Preview, save or replace SplashBoard app launch screens"),
                keywords: "splashboard launch screen 启动图 开屏 画面"
            ),
            TweakItemSpec(
                id: .walletCard,
                category: .apps,
                symbol: "creditcard.fill",
                tint: .orange,
                title: Bi("Apple 钱包卡面美化", "Wallet Card Face"),
                shortTitle: Bi("钱包卡面", "Wallet Cards"),
                subtitle: Bi("公交卡/银行卡缩放裁剪、50+ 内置卡面画廊与一键批量换卡", "Crop photos, 50+ built-in card gallery & bulk pass skins"),
                keywords: "wallet pass pkpass card 钱包 卡面 公交卡 交通卡 银行卡"
            ),
            TweakItemSpec(
                id: .appBadges,
                category: .apps,
                symbol: "app.badge.fill",
                tint: .red,
                title: Bi("应用红点角标管理", "App Badges"),
                shortTitle: Bi("红点角标", "App Badges"),
                subtitle: Bi("一键清空全机桌面红点或自定义任意应用角标数字与文字", "Clear all red notification badges or set custom badge text"),
                keywords: "badge notification red dot 红点 角标 通知 清空 快捷指令"
            ),
            TweakItemSpec(
                id: .carPlayWallpaper,
                category: .apps,
                symbol: "car.fill",
                tint: .teal,
                title: Bi("CarPlay 车载壁纸替换", "CarPlay Wallpaper"),
                shortTitle: Bi("车载壁纸", "CarPlay"),
                subtitle: Bi("预览并原地替换车载 CarPlay 深色与浅色 .cpbitmap 壁纸", "Preview & replace CarPlay Dark and Light wallpapers"),
                keywords: "carplay cpbitmap car 车载 壁纸"
            ),
            TweakItemSpec(
                id: .customRingtones,
                category: .apps,
                symbol: "music.quarternote.3",
                tint: .accentColor,
                title: Bi("免电脑原生来电铃声直写", "Custom System Ringtones"),
                shortTitle: Bi("原生来电铃声", "Ringtones"),
                subtitle: Bi("导入音视频自动裁剪编码 .m4r，直写系统电话铃声列表", "Trim audio/video to ≤38s .m4r & register in Ringtones.plist"),
                keywords: "ringtone m4r audio video 来电 电话 铃声 转码 直写"
            ),
            TweakItemSpec(
                id: .appNotificationSounds,
                category: .apps,
                symbol: "bell.and.waves.left.and.right.fill",
                tint: .pink,
                title: Bi("应用通知铃声替换", "App Notification Sounds"),
                shortTitle: Bi("应用通知铃声", "App Sounds"),
                subtitle: Bi("免电脑扫描应用内置音效名，自动转码替换微信/QQ 等通知音", "On-device bundle audio scanner & custom notification sound replacer"),
                keywords: "sound ringtone notification 微信 qq 通知 铃声 提示音"
            ),
            TweakItemSpec(
                id: .appGroupHub,
                category: .apps,
                symbol: "network",
                tint: .indigo,
                title: Bi("共享组分流规则导出", "AppGroup Routing Hub"),
                shortTitle: Bi("分流规则导出", "Routing Hub"),
                subtitle: Bi("向 Shadowrocket / Loon / Stash / Surge 等共享组联动导出 AI 分流规则", "Export Apple Intelligence routing rules to proxy AppGroups"),
                keywords: "appleflow shadowrocket surge loon stash 代理 分流 规则"
            ),

            // backupsAndClean
            TweakItemSpec(
                id: .unifiedBackups,
                category: .backupsAndClean,
                symbol: "clock.arrow.circlepath",
                tint: .blue,
                title: Bi("系统美化与卡面统一备份中心", "Unified Customization Backups"),
                shortTitle: Bi("统一备份中心", "Backup Center"),
                subtitle: Bi("集中查看并一键还原桌面布局、卡面、状态栏、图标、录音音与系统偏好", "View & restore layout, Wallet, Status Bar, icons, tones & prefs"),
                keywords: "backup restore 备份 还原 恢复"
            ),
            TweakItemSpec(
                id: .appDataBackup,
                category: .backupsAndClean,
                symbol: "shippingbox.fill",
                tint: .green,
                title: Bi("应用与游戏存档暂存舱", "App Save Manager & APFS Vault"),
                shortTitle: Bi("应用存档暂存", "App Saves"),
                subtitle: Bi("APFS clonefile 零空间秒级换签暂存与跨容器存档导出恢复", "Zero-space APFS clonefile resigning vault & app data backup"),
                keywords: "apfs clonefile save backup 微信 存档 换签 暂存舱"
            ),
            TweakItemSpec(
                id: .cacheCleaner,
                category: .backupsAndClean,
                symbol: "sparkles",
                tint: .cyan,
                title: Bi("容器缓存与深水区专清", "Cache & Deep App Slimming"),
                shortTitle: Bi("缓存与深水区", "Cache Cleaner"),
                subtitle: Bi("通用缓存极速清理 + 微信/Telegram/短视频深水区膨胀专清（不伤聊天）", "Fast POSIX cache cleanup + WeChat/Telegram/short-video deep slimming"),
                keywords: "cache clean storage wechat telegram douyin 缓存 清理 深水区 微信 小程序 视频号"
            ),
            TweakItemSpec(
                id: .adCacheBlocker,
                category: .backupsAndClean,
                symbol: "lock.shield.fill",
                tint: .orange,
                title: Bi("开屏广告嗅探与精准锁死", "Splash Ad Sniffer & Blocker"),
                shortTitle: Bi("去开屏广告", "Ad Blocker"),
                subtitle: Bi("内置目录库 + 未知开屏 SDK 魔数嗅探预览、只读防重建锁与 JSON 规则共享", "Built-in catalog + unknown SDK sniffer, chmod lock & portable JSON rules"),
                keywords: "ad splash chmod sniffer 开屏 广告 嗅探 锁死 净化"
            ),

            // diagnostics
            TweakItemSpec(
                id: .powerTelemetry,
                category: .diagnostics,
                symbol: "battery.100percent.bolt",
                tint: .green,
                title: Bi("电池实验室与温控遥测", "Battery Lab & Thermals"),
                shortTitle: Bi("电池实验室", "Battery Lab"),
                subtitle: Bi("防改区物理容量校准、45 天衰减曲线、15 档内阻、原装验机与实时功耗", "Region-calibrated health, 45d charts, Ra resistance, checkup & live wattage"),
                keywords: "battery battlab ra qmax power thermal 电池 寿命 健康 内阻 验机 温控 功耗"
            ),
            TweakItemSpec(
                id: .crashDiagnostics,
                category: .diagnostics,
                symbol: "exclamationmark.octagon.fill",
                tint: .red,
                title: Bi("崩溃与杀后台日志分析", "Crash & Jetsam Diagnostics"),
                shortTitle: Bi("崩溃与杀后台", "Crash Logs"),
                subtitle: Bi("解析系统 .ips 闪退报告与 Jetsam 内存不足杀后台记录", "Inspect system .ips crash reports and Jetsam memory kills"),
                keywords: "crash ips jetsam panic 崩溃 闪退 杀后台 日志"
            ),
            TweakItemSpec(
                id: .aiGatewayDiagnostics,
                category: .diagnostics,
                symbol: "globe.americas.fill",
                tint: .purple,
                title: Bi("Apple 智能准入与报告联检", "AI Geo-Verdict & Report Check"),
                shortTitle: Bi("AI 准入联检", "AI Tri-Check"),
                subtitle: Bi("实测苹果 gspe1-ssl 准入国家码、5 路分流出口与 AI 报告离线解读", "Live gspe1-ssl country probe, 5-lane PCC routing & offline report decoder"),
                keywords: "apple intelligence pcc gspe1 chatgpt report 准入 国家码 分流 体检 报告"
            ),
            TweakItemSpec(
                id: .voiceMemosAI,
                category: .diagnostics,
                symbol: "waveform.circle.fill",
                tint: .teal,
                title: Bi("语音备忘录提取与 AI 体检", "Voice Memos & AI Model Check"),
                shortTitle: Bi("录音与 AI 体检", "AI & Memos"),
                subtitle: Bi("跨容器无损提取语音备忘录原文件并核验本地 Apple 智能模型落盘状态", "Export lossless Voice Memos & verify on-device AI model assets"),
                keywords: "voice memos ai model 语音备忘录 录音 模型 体检"
            ),

            // advanced
            TweakItemSpec(
                id: .agentBridge,
                category: .advanced,
                symbol: "cable.connector.horizontal",
                tint: .accentColor,
                title: Bi("Mac 联机探测与读写桥", "Mac USB & LAN Agent Bridge"),
                shortTitle: Bi("Mac 联机桥", "Mac Bridge"),
                subtitle: Bi("USB / 局域网动态 PIN 读写全机容器、Plist 改键刷缓存、锁广告与前后快照抓包", "USB/LAN PIN-guarded container R/W, Plist patching + cfprefsd sync, ad-lock & A/B snapshot diff"),
                keywords: "mac usb bridge usbmuxd diff plist sqlite write 联机 读写 探测 抓包 快照 对比 改键"
            ),
            TweakItemSpec(
                id: .mobileGestalt,
                category: .advanced,
                symbol: "cpu.fill",
                tint: .red,
                title: Bi("MobileGestalt 底层修改", "MobileGestalt Tweaks"),
                shortTitle: "MG",
                subtitle: Bi("国行 AI / 海外 eSIM 解锁、免改机型 SiriMode=2、灵动岛与原厂双备份", "Apple Intelligence, eSIM, SiriMode=2, Dynamic Island & factory vault"),
                keywords: "mobilegestalt ai siri esim facetime 灵动岛 国行 面容 faceid"
            ),
            TweakItemSpec(
                id: .sandboxTokens,
                category: .advanced,
                symbol: "key.horizontal.fill",
                tint: .blue,
                title: Bi("漏洞路由与沙盒令牌", "Exploit Route & Sandbox Tokens"),
                shortTitle: Bi("路由与令牌", "Exploit Route"),
                subtitle: Bi("切换 Auto / splork / worse_query 路由，签发或导入 blobswap 令牌", "Switch Auto / splork / worse_query & manage blobswap tokens"),
                keywords: "splork worse_query blobswap token livecontainer 路由 沙盒 令牌"
            ),
            TweakItemSpec(
                id: .configSupervision,
                category: .advanced,
                symbol: "checkmark.shield.fill",
                tint: .indigo,
                title: Bi("系统配置与伪监管清理", "Supervision & Config Profiles"),
                shortTitle: Bi("配置与监管", "Supervision"),
                subtitle: Bi("修改锁屏底部签名文字、设备铭牌，体检并清除伪监管防 403 死锁", "Lock Screen footnote, asset tag & safe fake-supervision cleanup"),
                keywords: "supervision mdm footnote 监管 锁屏 文字 铭牌"
            ),
            TweakItemSpec(
                id: .fileOperations,
                category: .advanced,
                symbol: "doc.on.doc.fill",
                tint: .gray,
                title: Bi("任意系统文件替换", "Custom File Operations"),
                shortTitle: Bi("任意文件替换", "File Ops"),
                subtitle: Bi("创建可重复执行的自定义路径文件覆盖或批量删除任务队列", "Create reusable custom file replacement or deletion operations"),
                keywords: "file replace delete 任意 文件 替换 操作"
            ),
        ]
    }
}
