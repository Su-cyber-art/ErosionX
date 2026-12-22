//
//  TweaksView.swift
//  Erosion
//
//  Created by lunginspector on 8/26/26.
//

import SwiftUI


struct TweaksView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink(Bi("自定义锁屏壁纸（含视频转壁纸）", "Lock Screen Wallpapers & Video Maker"), destination: PosterBoardView())
                    NavigationLink(Bi("锁屏密码按键主题 (.passthm)", "Passcode Theme (.passthm)"), destination: LockScreenTool(refreshSpringBoard: { ErosionManager.shared.shouldRespring = true }))
                    NavigationLink(Bi("液态玻璃（Liquid Glass）精细调节", "Liquid Glass Customization"), destination: LiquidGlassTool())
                    NavigationLink(Bi("状态栏深度定制（运营商 / 图标隐藏）", "Status Bar (Carrier, Bars & Icon Hide)"), destination: StatusBarTool())
                    NavigationLink(Bi("Apple 钱包（Wallet）卡面美化", "Wallet Card Face"), destination: WalletCardTool())
                    NavigationLink(Bi("自定义桌面应用图标", "Custom App Icons"), destination: IconThemeTool())
                    NavigationLink(Bi("AI 桌面图标整理与布局快照", "AI Home Organizer & Snapshots"), destination: HomeOrganizerTool())
                    NavigationLink(Bi("应用红点角标自定义与一键清空", "App Badges & Clear All"), destination: BadgeTool())
                    NavigationLink(Bi("CarPlay 车载壁纸替换", "CarPlay Wallpaper"), destination: CarPlayWallpaperTool())
                    NavigationLink(Bi("应用启动图定制", "App Launch Images"), destination: LaunchImagesView())
                    NavigationLink("拨号键盘美化", destination: KeypadView())
                } header: {
                    HeaderLabel("外观与桌面定制", symbol: "paintbrush")
                }

                Section {
                    NavigationLink(Bi("隔空投送（AirDrop）永久所有人开放", "AirDrop Permanent “Everyone”"), destination: AirDropTool())
                    NavigationLink(Bi("通话录音提示音静音", "Call Recording Tones Silence"), destination: CallToneTool())
                    NavigationLink(Bi("应用通知铃声替换", "App Notification Sounds"), destination: AppSoundReplacerView())
                    NavigationLink(Bi("Apple Watch 跨版本双向配对", "Watch Cross-Version Pairing"), destination: WatchPairingTool())
                    NavigationLink(Bi("原生相机隐藏专业功能", "Hidden Pro Camera Switches"), destination: SpringBoardTool(domains: [.camera], titleKey: "Camera"))
                    NavigationLink(
                        Bi("系统全局隐藏偏好开关（80+ 项）", "System Preference Tweaks (80+ Switches)"),
                        destination: SpringBoardTool(
                            domains: [.springboard, .globalPreferences, .coreAnimation, .pasteboard, .accessibility, .safari, .softwareUpdateServices, .mobileSoftwareUpdate, .coreMotion, .chronod],
                            titleKey: "System Tweaks"
                        )
                    )
                } header: {
                    HeaderLabel(Bi("音效、破限与原生增强", "Audio, Unlocks & Native Tweaks"), symbol: "slider.horizontal.3")
                }

                Section {
                    NavigationLink(Bi("系统美化与卡面统一备份中心", "Unified Backups & Restore Center"), destination: BackupsView())
                    NavigationLink(Bi("状态栏预设与配置导入导出", "Status Bar Presets & Settings Transfer"), destination: SettingsTransfer())
                    NavigationLink("应用与游戏存档管理", destination: AppDataBackupView())
                    NavigationLink("容器缓存扫描与清理", destination: CacheCleanerView())
                    NavigationLink(
                        LocalizationManager.isEnglish ? "Splash Ad Cache Blocker (chmod)" : "开屏广告缓存精准锁死",
                        destination: AdCacheBlockerView()
                    )
                } header: {
                    HeaderLabel("应用存档与空间清理", symbol: "externaldrive.badge.checkmark")
                }
                
                Section {
                    if mgSupported() || weOnADebugBuild {
                        NavigationLink("MobileGestalt 修改", destination: GestaltView())
                    }
                    NavigationLink(Bi("漏洞路由与沙盒令牌 (splork / blobswap)", "Exploit Route & Sandbox Tokens"), destination: SandboxTokenView())
                    NavigationLink("系统配置与监管", destination: ConfigView())
                    NavigationLink("任意文件替换", destination: OperationsView())
                } header: {
                    HeaderLabel("系统底层", symbol: "gear")
                }

                Section {
                    NavigationLink(Bi("电池寿命与温控统计", "Battery & Thermal Telemetry"), destination: PowerTelemetryView())
                    NavigationLink(Bi("崩溃与杀后台日志", "Crash & Jetsam Logs"), destination: CrashDiagnosticsView())
                    NavigationLink(Bi("共享组分流规则导出", "Routing Rules & AppGroup Export"), destination: AppGroupHubView())
                    NavigationLink(Bi("语音备忘录提取与 AI 体检", "Voice Memos & AI Model Check"), destination: VoiceMemosAIView())
                    NavigationLink(Bi("美化与偏好操作日志", "Facet Tweaks Session Log"), destination: FacetSessionLogView())
                } header: {
                    HeaderLabel(Bi("诊断与扩展工具", "Diagnostics & Extras"), symbol: "flask")
                }
            }
            .navigationTitle("功能修改")
        }
    }
}
