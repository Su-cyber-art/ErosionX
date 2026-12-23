// SPDX-License-Identifier: GPL-3.0-only
//
//  TweaksView.swift
//  ErosionX
//
//  Apple-native Categorized Bento Hub (Shortcuts / Reminders style) + iOS Settings
//  inset-grouped sub-pages, native .searchable filter, and customizable pinned tiles.
//

import SwiftUI

nonisolated enum TweakItemID: String, CaseIterable, Identifiable, Hashable {
    // Lock Screen & Home Visuals
    case posterBoard
    case passcodeTheme
    case liquidGlass
    case customIcons
    case homeOrganizer
    case launchImages

    // Status Bar, Wallet & CarPlay
    case statusBar
    case settingsTransfer
    case walletCard
    case appBadges
    case carPlayWallpaper
    case dialerKeypad

    // Unlocks, Audio & Camera
    case airdrop
    case callToneSilence
    case appNotificationSounds
    case watchPairing
    case proCamera
    case systemTweaks

    // System Core & Sandbox Route
    case mobileGestalt
    case sandboxTokens
    case configSupervision
    case fileOperations

    // Backups, Saves & Space Cleanup
    case unifiedBackups
    case appDataBackup
    case cacheCleaner
    case adCacheBlocker

    // Diagnostics & Cross-Container
    case powerTelemetry
    case crashDiagnostics
    case appGroupHub
    case voiceMemosAI

    var id: String { rawValue }
}

nonisolated enum TweakCategoryID: String, CaseIterable, Identifiable, Hashable {
    case visuals
    case statusAndCards
    case unlocksAndMedia
    case systemCore
    case backupsAndClean
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .visuals:
            return Bi("锁屏与桌面视觉", "Lock Screen & Home")
        case .statusAndCards:
            return Bi("状态栏、卡包与车载", "Status Bar, Wallet & Car")
        case .unlocksAndMedia:
            return Bi("破限、音效与相机", "Unlocks, Audio & Camera")
        case .systemCore:
            return Bi("系统底层与沙盒路由", "System Core & Routes")
        case .backupsAndClean:
            return Bi("备份、存档与净化", "Backups, Saves & Clean")
        case .diagnostics:
            return Bi("硬件诊断与跨容器", "Diagnostics & Extras")
        }
    }

    var subtitle: String {
        switch self {
        case .visuals:
            return Bi("动态视频壁纸 · 密码主题 · 液态玻璃 · 桌面图标", "Video wallpapers, Passcode, Liquid Glass, Icons")
        case .statusAndCards:
            return Bi("双卡运营商与图标隐藏 · 钱包卡面 · 红点 · CarPlay", "Status Bar, Wallet cards, Badges, CarPlay")
        case .unlocksAndMedia:
            return Bi("AirDrop 永久 · 通话录音静音 · 手表配对 · 相机与 80+ 开关", "AirDrop, Call silence, Watch, Camera & 80+ switches")
        case .systemCore:
            return Bi("MobileGestalt · splork / blobswap 令牌 · 监管排查", "MobileGestalt, splork/blobswap tokens, Supervision")
        case .backupsAndClean:
            return Bi("统一美化还原 · APFS 换签暂存舱 · 缓存与去开屏广告", "Unified restore, APFS save vault, Cache & Ad lock")
        case .diagnostics:
            return Bi("电池温控 · 崩溃日志 · 代理分流规则 · 录音提取", "Battery, Crash logs, Routing export, Voice Memos")
        }
    }

    var symbol: String {
        switch self {
        case .visuals: return "paintbrush.fill"
        case .statusAndCards: return "creditcard.fill"
        case .unlocksAndMedia: return "bolt.fill"
        case .systemCore: return "cpu.fill"
        case .backupsAndClean: return "externaldrive.fill.badge.checkmark"
        case .diagnostics: return "waveform.path.ecg"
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

enum TweakCatalog {
    static var availableItems: [TweakItemSpec] {
        allItems.filter { item in
            if item.id == .mobileGestalt {
                return mgSupported() || weOnADebugBuild
            }
            return true
        }
    }

    static func items(in category: TweakCategoryID) -> [TweakItemSpec] {
        availableItems.filter { $0.category == category }
    }

    static func item(for id: TweakItemID) -> TweakItemSpec? {
        availableItems.first { $0.id == id }
    }

    static func tint(for category: TweakCategoryID) -> Color {
        switch category {
        case .visuals: return .indigo
        case .statusAndCards: return .blue
        case .unlocksAndMedia: return .orange
        case .systemCore: return .red
        case .backupsAndClean: return .green
        case .diagnostics: return .teal
        }
    }

    private static var allItems: [TweakItemSpec] {
        [
            // 1. Lock Screen & Home Visuals
            TweakItemSpec(
                id: .posterBoard,
                category: .visuals,
                symbol: "photo.on.rectangle.angled",
                tint: .indigo,
                title: Bi("自定义锁屏壁纸", "Lock Screen Wallpapers"),
                shortTitle: Bi("锁屏动态壁纸", "Wallpapers"),
                subtitle: Bi("导入 .tendies 壁纸包或将相册视频直转 30fps 动态壁纸", "Import .tendies or convert Photos videos to 30fps wallpapers"),
                keywords: "posterboard wallpaper video caml tendies 锁屏 动态 视频 壁纸"
            ),
            TweakItemSpec(
                id: .passcodeTheme,
                category: .visuals,
                symbol: "circle.grid.3x3.fill",
                tint: .purple,
                title: Bi("锁屏密码按键主题", "Passcode Key Theme"),
                shortTitle: Bi("密码键主题", "Passcode"),
                subtitle: Bi("导入 .passthm / ZIP 替换真锁屏 0–9 解锁数字圆键图案", "Import .passthm / ZIP artwork for 0–9 Lock Screen keys"),
                keywords: "passcode passthm telephonyui 锁屏 密码 按键 主题"
            ),
            TweakItemSpec(
                id: .liquidGlass,
                category: .visuals,
                symbol: "drop.halffull",
                tint: .cyan,
                title: Bi("液态玻璃精细调节", "Liquid Glass"),
                shortTitle: Bi("液态玻璃", "Liquid Glass"),
                subtitle: Bi("实时动态预览、去透明黑影、分区去亮边与老应用强制启用", "Live preview, clear shadow, rim highlights & legacy apps"),
                keywords: "liquid glass solarium dock 液态玻璃 毛玻璃 亮边 黑影 折射"
            ),
            TweakItemSpec(
                id: .customIcons,
                category: .visuals,
                symbol: "apps.iphone",
                tint: .pink,
                title: Bi("自定义桌面应用图标", "Custom App Icons"),
                shortTitle: Bi("桌面换图标", "App Icons"),
                subtitle: Bi("免跳横幅原地替换桌面图标并自动隐藏原应用图标", "Replace Home Screen icons in-place & auto-hide originals"),
                keywords: "icon webclip theme 桌面 应用 图标 美化 主题"
            ),
            TweakItemSpec(
                id: .homeOrganizer,
                category: .visuals,
                symbol: "sparkles.rectangle.stack",
                tint: .mint,
                title: Bi("AI 桌面图标整理与快照", "AI Home Organizer"),
                shortTitle: Bi("桌面整理", "Organizer"),
                subtitle: Bi("桌面布局快照备份还原与 AI 智能自动归类文件夹", "Home Screen layout snapshots & AI folder grouping"),
                keywords: "home organizer layout iconstate 桌面 整理 布局 快照 文件夹"
            ),
            TweakItemSpec(
                id: .launchImages,
                category: .visuals,
                symbol: "iphone.sizes",
                tint: .blue,
                title: Bi("应用启动图定制", "App Launch Images"),
                shortTitle: Bi("应用启动图", "Launch Image"),
                subtitle: Bi("预览导出原尺寸 SplashBoard 启动画面或替换为相册图片", "Preview, save or replace SplashBoard app launch screens"),
                keywords: "splashboard launch screen 启动图 开屏 画面"
            ),

            // 2. Status Bar, Wallet & CarPlay
            TweakItemSpec(
                id: .statusBar,
                category: .statusAndCards,
                symbol: "cellularbars",
                tint: .blue,
                title: Bi("状态栏深度定制", "Status Bar Overrides"),
                shortTitle: Bi("状态栏定制", "Status Bar"),
                subtitle: Bi("双卡运营商文字、5GA/卫星标、信号电量与隐藏 VPN 等图标", "Dual-SIM carrier, 5GA/satellite, bars & hide VPN/system icons"),
                keywords: "statusbar carrier 5g 5ga vpn battery 状态栏 运营商 信号 图标 隐藏"
            ),
            TweakItemSpec(
                id: .settingsTransfer,
                category: .statusAndCards,
                symbol: "arrow.left.arrow.right.square.fill",
                tint: .indigo,
                title: Bi("状态栏预设导入与导出", "Presets & Settings Transfer"),
                shortTitle: Bi("预设导入导出", "Presets"),
                subtitle: Bi("将状态栏配置与预设打包为 JSON 文件备份或跨设备分享", "Import or export Status Bar configurations & presets"),
                keywords: "preset json export import 状态栏 预设 导入 导出"
            ),
            TweakItemSpec(
                id: .walletCard,
                category: .statusAndCards,
                symbol: "creditcard.fill",
                tint: .orange,
                title: Bi("Apple 钱包卡面美化", "Wallet Card Face"),
                shortTitle: Bi("钱包卡面", "Wallet Cards"),
                subtitle: Bi("公交卡/银行卡缩放裁剪、50+ 内置卡面画廊与一键批量换卡", "Crop photos, 50+ built-in card gallery & bulk pass skins"),
                keywords: "wallet pass pkpass card 钱包 卡面 公交卡 交通卡 银行卡"
            ),
            TweakItemSpec(
                id: .appBadges,
                category: .statusAndCards,
                symbol: "app.badge.fill",
                tint: .red,
                title: Bi("应用红点角标管理", "App Badges"),
                shortTitle: Bi("红点角标", "App Badges"),
                subtitle: Bi("一键清空全机桌面红点或自定义任意应用角标数字与文字", "Clear all red notification badges or set custom badge text"),
                keywords: "badge notification red dot 红点 角标 通知 清空 快捷指令"
            ),
            TweakItemSpec(
                id: .carPlayWallpaper,
                category: .statusAndCards,
                symbol: "car.fill",
                tint: .teal,
                title: Bi("CarPlay 车载壁纸替换", "CarPlay Wallpaper"),
                shortTitle: Bi("车载壁纸", "CarPlay"),
                subtitle: Bi("预览并原地替换车载 CarPlay 深色与浅色 .cpbitmap 壁纸", "Preview & replace CarPlay Dark and Light wallpapers"),
                keywords: "carplay cpbitmap car 车载 壁纸"
            ),
            TweakItemSpec(
                id: .dialerKeypad,
                category: .statusAndCards,
                symbol: "phone.fill",
                tint: .green,
                title: Bi("电话拨号键盘美化", "Phone Dialer Keypad"),
                shortTitle: Bi("拨号盘美化", "Dialer Keypad"),
                subtitle: Bi("自定义系统「电话」应用内的拨号数字按键贴图与主题", "Customize keypad button artwork inside the Phone app"),
                keywords: "phone keypad dialer 电话 拨号 键盘"
            ),

            // 3. Unlocks, Audio & Camera
            TweakItemSpec(
                id: .airdrop,
                category: .unlocksAndMedia,
                symbol: "dot.radiowaves.left.and.right",
                tint: .blue,
                title: Bi("隔空投送永久所有人", "AirDrop Permanent Everyone"),
                shortTitle: Bi("隔空投送破限", "AirDrop"),
                subtitle: Bi("解除 10 分钟自动退回限制，点应用当场秒生效（国行通用）", "Remove 10-minute Everyone timeout instantly without respring"),
                keywords: "airdrop sharingd everyone 10分钟 隔空投送 所有人"
            ),
            TweakItemSpec(
                id: .callToneSilence,
                category: .unlocksAndMedia,
                symbol: "waveform.slash",
                tint: .red,
                title: Bi("通话录音提示音静音", "Silence Call Recording Tones"),
                shortTitle: Bi("通话录音静音", "Call Silence"),
                subtitle: Bi("静音通话录音开始与结束提示音，支持防覆盖文件锁与还原", "Silence call recording disclosure tones with lock & restore"),
                keywords: "call recording tone silence airbeep 通话 录音 提示音 静音"
            ),
            TweakItemSpec(
                id: .appNotificationSounds,
                category: .unlocksAndMedia,
                symbol: "bell.and.waves.left.and.right.fill",
                tint: .pink,
                title: Bi("应用通知铃声替换", "App Notification Sounds"),
                shortTitle: Bi("应用通知铃声", "App Sounds"),
                subtitle: Bi("免电脑扫描应用内置音效名，自动转码替换微信/QQ 等通知音", "On-device bundle audio scanner & custom notification sound replacer"),
                keywords: "sound ringtone notification 微信 qq 通知 铃声 提示音"
            ),
            TweakItemSpec(
                id: .watchPairing,
                category: .unlocksAndMedia,
                symbol: "applewatch.radiowaves.left.and.right",
                tint: .orange,
                title: Bi("Apple Watch 跨版配对", "Watch Cross-Version Pairing"),
                shortTitle: Bi("手表跨版配对", "Watch Pairing"),
                subtitle: Bi("双向解除 NanoRegistry 限制：低系统配新表或高系统配老表", "Pair newer watchOS without updating iOS or revive legacy Watches"),
                keywords: "apple watch pairing nanoregistry 手表 跨版本 配对"
            ),
            TweakItemSpec(
                id: .proCamera,
                category: .unlocksAndMedia,
                symbol: "camera.aperture",
                tint: .yellow,
                title: Bi("原生相机隐藏专业功能", "Hidden Pro Camera Switches"),
                shortTitle: Bi("相机专业开关", "Pro Camera"),
                subtitle: Bi("开启实时直方图、长焦画中画、快门白平衡常驻与前后双摄录像", "Live histogram, telephoto PIP, pro indicators & dual video"),
                keywords: "camera histogram pip dual video 相机 直方图 画中画 双摄 快门"
            ),
            TweakItemSpec(
                id: .systemTweaks,
                category: .unlocksAndMedia,
                symbol: "slider.horizontal.3",
                tint: .purple,
                title: Bi("系统全局隐藏偏好（80+ 项）", "System Hidden Tweaks (80+)"),
                shortTitle: Bi("系统隐藏开关", "System Tweaks"),
                subtitle: Bi("时间秒数、外接高刷 VRR、Metal FPS 浮窗、操作按钮与低电免打扰", "Time seconds, external VRR, Metal HUD, Action Button & more"),
                keywords: "preferences springboard metal fps hud vrr safari 时间 秒数 高刷 低电量 横屏"
            ),

            // 4. System Core & Sandbox Routes
            TweakItemSpec(
                id: .mobileGestalt,
                category: .systemCore,
                symbol: "cpu.fill",
                tint: .red,
                title: Bi("MobileGestalt 底层修改", "MobileGestalt Tweaks"),
                shortTitle: "MobileGestalt",
                subtitle: Bi("国行 AI / 海外 eSIM 解锁、免改机型 SiriMode=2、灵动岛与原厂双备份", "Apple Intelligence, eSIM, SiriMode=2, Dynamic Island & factory vault"),
                keywords: "mobilegestalt ai siri esim facetime 灵动岛 国行 面容 faceid"
            ),
            TweakItemSpec(
                id: .sandboxTokens,
                category: .systemCore,
                symbol: "key.horizontal.fill",
                tint: .blue,
                title: Bi("漏洞路由与沙盒令牌", "Exploit Route & Sandbox Tokens"),
                shortTitle: Bi("路由与令牌", "Exploit Route"),
                subtitle: Bi("切换 Auto / splork / worse_query 路由，签发或导入 blobswap 令牌", "Switch Auto / splork / worse_query & manage blobswap tokens"),
                keywords: "splork worse_query blobswap token livecontainer 路由 沙盒 令牌"
            ),
            TweakItemSpec(
                id: .configSupervision,
                category: .systemCore,
                symbol: "checkmark.shield.fill",
                tint: .indigo,
                title: Bi("系统配置与伪监管清理", "Supervision & Config Profiles"),
                shortTitle: Bi("配置与监管", "Supervision"),
                subtitle: Bi("修改锁屏底部签名文字、设备铭牌，体检并清除伪监管防 403 死锁", "Lock Screen footnote, asset tag & safe fake-supervision cleanup"),
                keywords: "supervision mdm footnote 监管 锁屏 文字 铭牌"
            ),
            TweakItemSpec(
                id: .fileOperations,
                category: .systemCore,
                symbol: "doc.on.doc.fill",
                tint: .gray,
                title: Bi("任意系统文件替换", "Custom File Operations"),
                shortTitle: Bi("任意文件替换", "File Ops"),
                subtitle: Bi("创建可重复执行的自定义路径文件覆盖或批量删除任务队列", "Create reusable custom file replacement or deletion operations"),
                keywords: "file replace delete 任意 文件 替换 操作"
            ),

            // 5. Backups, Saves & Space Cleanup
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
                title: Bi("容器缓存扫描与清理", "Container Cache Cleaner"),
                shortTitle: Bi("容器缓存清理", "Cache Cleaner"),
                subtitle: Bi("POSIX fstatat 极速扫描全机应用与共享组缓存垃圾并安全释放空间", "Fast POSIX scan & cleanup across app and AppGroup caches"),
                keywords: "cache clean storage 缓存 清理 垃圾 空间"
            ),
            TweakItemSpec(
                id: .adCacheBlocker,
                category: .backupsAndClean,
                symbol: "lock.shield.fill",
                tint: .orange,
                title: Bi("开屏广告缓存精准锁死", "Splash Ad Cache Blocker"),
                shortTitle: Bi("去开屏广告", "Ad Blocker"),
                subtitle: Bi("精准清空第三方应用开屏广告目录并施加 chmod 0555 只读防重生锁", "Purge & chmod-lock splash ad cache folders across apps"),
                keywords: "ad splash chmod 开屏 广告 锁死 净化"
            ),

            // 6. Diagnostics & Cross-Container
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
                id: .appGroupHub,
                category: .diagnostics,
                symbol: "network",
                tint: .indigo,
                title: Bi("共享组分流规则导出", "AppGroup Routing Hub"),
                shortTitle: Bi("分流规则导出", "Routing Hub"),
                subtitle: Bi("向 Shadowrocket / Loon / Stash / Surge 等共享组联动导出 AI 分流规则", "Export Apple Intelligence routing rules to proxy AppGroups"),
                keywords: "appleflow shadowrocket surge loon stash 代理 分流 规则"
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
        ]
    }
}

extension TweakItemSpec {
    var safeSymbol: String {
        symbol == "Recordingtape" ? "waveform.circle.fill" : symbol
    }
}

// MARK: - Destination Router

struct TweakDestinationView: View {
    let itemID: TweakItemID

    var body: some View {
        switch itemID {
        case .posterBoard:
            PosterBoardView()
        case .passcodeTheme:
            LockScreenTool(refreshSpringBoard: { ErosionManager.shared.shouldRespring = true })
        case .liquidGlass:
            LiquidGlassTool()
        case .customIcons:
            IconThemeTool()
        case .homeOrganizer:
            HomeOrganizerTool()
        case .launchImages:
            LaunchImagesView()
        case .statusBar:
            StatusBarTool()
        case .settingsTransfer:
            SettingsTransfer()
        case .walletCard:
            WalletCardTool()
        case .appBadges:
            BadgeTool()
        case .carPlayWallpaper:
            CarPlayWallpaperTool()
        case .dialerKeypad:
            KeypadView()
        case .airdrop:
            AirDropTool()
        case .callToneSilence:
            CallToneTool()
        case .appNotificationSounds:
            AppSoundReplacerView()
        case .watchPairing:
            WatchPairingTool()
        case .proCamera:
            SpringBoardTool(domains: [.camera], titleKey: "Camera")
        case .systemTweaks:
            SpringBoardTool(
                domains: [.springboard, .globalPreferences, .coreAnimation, .pasteboard, .accessibility, .safari, .softwareUpdateServices, .mobileSoftwareUpdate, .coreMotion, .chronod],
                titleKey: "System Tweaks"
            )
        case .mobileGestalt:
            GestaltView()
        case .sandboxTokens:
            SandboxTokenView()
        case .configSupervision:
            ConfigView()
        case .fileOperations:
            OperationsView()
        case .unifiedBackups:
            BackupsView()
        case .appDataBackup:
            AppDataBackupView()
        case .cacheCleaner:
            CacheCleanerView()
        case .adCacheBlocker:
            AdCacheBlockerView()
        case .powerTelemetry:
            PowerTelemetryView()
        case .crashDiagnostics:
            CrashDiagnosticsView()
        case .appGroupHub:
            AppGroupHubView()
        case .voiceMemosAI:
            VoiceMemosAIView()
        }
    }
}

// MARK: - Apple Native Settings Icon Badge & Row

struct NativeSettingIconBadge: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
    }
}

struct NativeTweakSettingsRow: View {
    let item: TweakItemSpec
    var isPinned: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            NativeSettingIconBadge(symbol: item.safeSymbol, tint: item.tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Main Hub View

struct TweaksView: View {
    @EnvironmentObject private var mgr: ErosionManager
    @ObservedObject private var langMgr = LocalizationManager.shared
    @ObservedObject private var stagingVault = APFSStagingVault.shared
    @AppStorage("ErosionX.access.route.v1") private var selectedRouteRaw: Int = Int(GXAccessRoute.auto.rawValue)
    @AppStorage("ErosionX.tweaks.layoutMode.v1") private var useListMode = false
    @AppStorage("ErosionX.tweaks.pinned.v1") private var pinnedRaw = "mobileGestalt,statusBar,liquidGlass,airdrop"
    @State private var searchText = ""

    private var hasForcedPatchedWorseQuery: Bool {
        isWorseQueryPatchedOS() && (GXAccessRoute(rawValue: selectedRouteRaw) ?? .auto) == .worseQuery
    }

    private var needsLiveContainerWarning: Bool {
        isRunningInLiveContainer()
            && !GXMGTokenAccess.hasSafeAppGroupForCurrentOS()
            && GXSandboxToken.activeTokenPaths().isEmpty
    }

    private var pinnedIDs: [TweakItemID] {
        pinnedRaw
            .split(separator: ",")
            .compactMap { TweakItemID(rawValue: String($0)) }
    }

    private var pinnedItems: [TweakItemSpec] {
        pinnedIDs.compactMap { TweakCatalog.item(for: $0) }
    }

    private func isPinned(_ id: TweakItemID) -> Bool {
        pinnedIDs.contains(id)
    }

    private func togglePin(_ id: TweakItemID) {
        var current = pinnedIDs
        if let idx = current.firstIndex(of: id) {
            current.remove(at: idx)
        } else {
            current.append(id)
        }
        pinnedRaw = current.map(\.rawValue).joined(separator: ",")
        Haptic.shared.play(.soft)
    }

    private var searchResults: [TweakItemSpec] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return TweakCatalog.availableItems.filter { item in
            item.title.localizedCaseInsensitiveContains(q)
                || item.shortTitle.localizedCaseInsensitiveContains(q)
                || item.subtitle.localizedCaseInsensitiveContains(q)
                || item.keywords.localizedCaseInsensitiveContains(q)
                || item.category.title.localizedCaseInsensitiveContains(q)
        }
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    searchResultsView
                } else if useListMode {
                    nativeGroupedSettingsList
                } else {
                    nativeBentoHub
                }
            }
            .navigationTitle("ErosionX")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: Bi("搜索 30+ 项功能（如 状态栏、eSIM、卡面、静音）", "Search 30+ tools (Status Bar, eSIM, Wallet…)")
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker(Bi("页面布局", "Layout"), selection: $useListMode) {
                            Label(Bi("分区卡片工作台", "Category Cards"), systemImage: "square.grid.2x2")
                                .tag(false)
                            Label(Bi("系统设置分组列表", "Grouped List"), systemImage: "list.bullet.indent")
                                .tag(true)
                        }
                        Divider()
                        Button {
                            mgr.shouldRespring = true
                        } label: {
                            Label(Bi("注销设备 (Respring)", "Respring Device"), systemImage: "arrow.clockwise")
                        }
                        if pinnedRaw != "mobileGestalt,statusBar,liquidGlass,airdrop" {
                            Button {
                                pinnedRaw = "mobileGestalt,statusBar,liquidGlass,airdrop"
                                Haptic.shared.play(.soft)
                            } label: {
                                Label(Bi("恢复默认常用置顶", "Reset Pinned Shortcuts"), systemImage: "arrow.counterclockwise")
                            }
                        }
                    } label: {
                        Image(systemName: useListMode ? "list.bullet.indent" : "square.grid.2x2")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        mgr.showConsole = true
                    } label: {
                        Label(Bi("运行终端", "Console"), systemImage: "apple.terminal")
                    }
                    Button {
                        mgr.showSettings = true
                    } label: {
                        Label(Bi("设置", "Settings"), systemImage: "gearshape")
                    }
                }
            }
            .navigationDestination(for: TweakCategoryID.self) { category in
                TweakCategoryDetailView(
                    category: category,
                    isPinned: isPinned,
                    onTogglePin: togglePin
                )
            }
            .navigationDestination(for: TweakItemID.self) { itemID in
                TweakDestinationView(itemID: itemID)
            }
        }
    }

    // MARK: 1. Apple Shortcuts / Reminders Style Bento Hub

    @ViewBuilder
    private var activeStatusBanners: some View {
        if stagingVault.activeStagedItemsCount > 0 {
            NavigationLink(value: TweakItemID.appDataBackup) {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.badge.exclamationmark")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi(
                            "暂存舱有 \(stagingVault.activeStagedItemsCount) 份待还原存档",
                            "\(stagingVault.activeStagedItemsCount) Snapshot(s) Awaiting Restore"
                        ))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        Text(Bi("完成还原前请勿卸载本应用，点击前往还原", "Do not uninstall before restoring · Tap to open"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(13)
                .background(
                    Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }

        if hasForcedPatchedWorseQuery {
            NavigationLink(value: TweakItemID.sandboxTokens) {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("当前强制选择了 worse_query (iOS 27.3+ 已修补)", "worse_query Forced on iOS 27.3+"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(Bi("点击切换回 Auto 或 splork 路由以恢复完整读写", "Tap to switch back to Auto or splork route"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(13)
                .background(
                    Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        } else if needsLiveContainerWarning {
            NavigationLink(value: TweakItemID.sandboxTokens) {
                HStack(spacing: 12) {
                    Image(systemName: "shippingbox.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("LiveContainer 宿主证书受保护", "LiveContainer Host Protected"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(Bi("请配置额外空 App Group 或点击导入 blobswap 沙盒令牌", "Add an unused App Group or tap to import a blobswap token"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(13)
                .background(
                    Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var nativeBentoHub: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                activeStatusBanners

                if !pinnedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(Bi("常用直达", "Pinned"), systemImage: "pin.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(Bi("长按任意功能可自定义", "Long-press any tool to pin"))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 4)

                        LazyVGrid(columns: gridColumns, spacing: 12) {
                            ForEach(pinnedItems) { item in
                                NavigationLink(value: item.id) {
                                    PinnedBentoTile(item: item)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        togglePin(item.id)
                                    } label: {
                                        Label(Bi("取消置顶", "Unpin from Top"), systemImage: "pin.slash")
                                    }
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Label(Bi("功能分区", "Categories"), systemImage: "square.grid.2x2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(TweakCategoryID.allCases) { category in
                            let count = TweakCatalog.items(in: category).count
                            NavigationLink(value: category) {
                                CategoryBentoCard(
                                    category: category,
                                    tint: TweakCatalog.tint(for: category),
                                    count: count
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: 2. Apple Settings Style Grouped Directory (Optional Mode)

    private var nativeGroupedSettingsList: some View {
        List {
            if !pinnedItems.isEmpty {
                Section {
                    ForEach(pinnedItems) { item in
                        NavigationLink(value: item.id) {
                            NativeTweakSettingsRow(item: item, isPinned: true)
                        }
                        .contextMenu {
                            pinContextMenuButton(for: item.id)
                        }
                    }
                } header: {
                    HeaderLabel(Bi("常用直达", "Pinned"), symbol: "pin.fill")
                }
            }

            ForEach(TweakCategoryID.allCases) { category in
                Section {
                    ForEach(TweakCatalog.items(in: category)) { item in
                        NavigationLink(value: item.id) {
                            NativeTweakSettingsRow(item: item, isPinned: isPinned(item.id))
                        }
                        .contextMenu {
                            pinContextMenuButton(for: item.id)
                        }
                    }
                } header: {
                    HeaderLabel(category.title, symbol: category.symbol)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: 3. Native Live Search Results

    @ViewBuilder
    private var searchResultsView: some View {
        if searchResults.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            List {
                Section {
                    ForEach(searchResults) { item in
                        NavigationLink(value: item.id) {
                            NativeTweakSettingsRow(item: item, isPinned: isPinned(item.id))
                        }
                        .contextMenu {
                            pinContextMenuButton(for: item.id)
                        }
                    }
                } header: {
                    Text(Bi("找到 \(searchResults.count) 项匹配功能", "\(searchResults.count) Matching Tool(s)"))
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    @ViewBuilder
    private func pinContextMenuButton(for id: TweakItemID) -> some View {
        if isPinned(id) {
            Button(role: .destructive) {
                togglePin(id)
            } label: {
                Label(Bi("从常用直达移除", "Unpin from Top"), systemImage: "pin.slash")
            }
        } else {
            Button {
                togglePin(id)
            } label: {
                Label(Bi("固定到常用直达", "Pin to Top"), systemImage: "pin.fill")
            }
        }
    }
}

// MARK: - Apple Reminders / Shortcuts Native Bento Cards

private struct PinnedBentoTile: View {
    let item: TweakItemSpec

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NativeSettingIconBadge(symbol: item.safeSymbol, tint: item.tint, size: 32)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.shortTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }
}

private struct CategoryBentoCard: View {
    let category: TweakCategoryID
    let tint: Color
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Image(systemName: category.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(tint.gradient, in: Circle())
                Spacer(minLength: 6)
                Text("\(count)")
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(category.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(category.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }
}

// MARK: - Category Sub-Page (Apple Settings InsetGrouped Detail)

private struct TweakCategoryDetailView: View {
    let category: TweakCategoryID
    let isPinned: (TweakItemID) -> Bool
    let onTogglePin: (TweakItemID) -> Void

    private var items: [TweakItemSpec] {
        TweakCatalog.items(in: category)
    }

    var body: some View {
        List {
            Section {
                ForEach(items) { item in
                    NavigationLink(value: item.id) {
                        NativeTweakSettingsRow(item: item, isPinned: isPinned(item.id))
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button {
                            onTogglePin(item.id)
                        } label: {
                            Label(
                                isPinned(item.id) ? Bi("取消置顶", "Unpin") : Bi("置顶", "Pin"),
                                systemImage: isPinned(item.id) ? "pin.slash.fill" : "pin.fill"
                            )
                        }
                        .tint(isPinned(item.id) ? .gray : .orange)
                    }
                    .contextMenu {
                        Button {
                            onTogglePin(item.id)
                        } label: {
                            Label(
                                isPinned(item.id) ? Bi("从常用直达移除", "Unpin from Top") : Bi("固定到常用直达", "Pin to Top"),
                                systemImage: isPinned(item.id) ? "pin.slash" : "pin.fill"
                            )
                        }
                    }
                }
            } footer: {
                Text(Bi("提示：左滑或长按任意功能可将其固定到「功能修改」顶部的常用直达面板。", "Tip: Swipe left or long-press any tool to pin it to the Pinned shortcuts grid."))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
