//
//  SettingsView.swift
//  Erosion
//
//  Created by lunginspector on 8/20/26.
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject private var langMgr = LocalizationManager.shared
    @AppStorage("autoRespring") var autoRespring = false
    @AppStorage(CSStoreEngine.fastScanDefaultsKey) var useCSStoreFastScan = true
    @AppStorage("ErosionX.access.route.v1") private var selectedRouteRaw: Int = Int(GXAccessRoute.auto.rawValue)
    @State private var activeTokenCount: Int = GXSandboxToken.activeTokenPaths().count
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 10) {
                        AppIconCell(image: Image(uiImage: AppInfo.appIcon ?? UIImage()))
                        VStack(spacing: 4) {
                            Text(AppInfo.appName)
                                .font(.title3.weight(.bold))
                            Text("v\(AppInfo.appVersion) (Build \(AppInfo.appBuild)) · \(build)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("iOS / iPadOS 26.0 – 27.4 Beta")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                        Text(Bi(
                            "融合 Erosion-CN 安全加固、GestaltX、Facet、BattLab 与原版 Erosion 的原生系统定制工具箱",
                            "Native iOS system customization suite uniting Erosion-CN, GestaltX, Facet, BattLab & Erosion"
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                Section(Bi("通用与沙盒引擎", "General & Sandbox Engine")) {
                    HStack(spacing: 12) {
                        ToolIcon(symbol: "globe", tint: .blue, size: 28)
                        Picker("界面语言", selection: $langMgr.languageModeRaw) {
                            Text("跟随系统").tag("system")
                            Text("简体中文").tag("zh-Hans")
                            Text("English").tag("en")
                        }
                    }

                    HStack(spacing: 12) {
                        ToolIcon(symbol: "arrow.triangle.2.circlepath", tint: .teal, size: 28)
                        Toggle("应用修改后自动注销", isOn: $autoRespring)
                    }

                    NavigationLink {
                        SandboxTokenView()
                    } label: {
                        let currentRoute = GXAccessRoute(rawValue: selectedRouteRaw) ?? .auto
                        HStack(spacing: 12) {
                            ToolIcon(symbol: "bolt.shield.fill", tint: Color.accentColor, size: 28)
                            Text(Bi("漏洞路由与沙盒令牌", "Exploit Route & Tokens"))
                            Spacer(minLength: 4)
                            Text(wq.effectiveRouteSummary(for: currentRoute, hasTokenCoverage: activeTokenCount > 0))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 12) {
                        ToolIcon(symbol: "sparkle.magnifyingglass", tint: .indigo, size: 28)
                        PlainToggle(
                            Bi("极速容器扫描", "Fast Container Indexing"),
                            subtitle: Bi("快速加载应用列表与名称", "Accelerates app list and name lookup"),
                            infoType: .info,
                            infoTitle: Bi("极速容器扫描说明", "Fast Container Indexing"),
                            infoMessage: "从 InternalDaemon 只读解析 com.apple.LaunchServices-*.csstore 二进制库（魔数 bdsl），可在数十毫秒内完成全机应用容器、扩展插件与 AppGroup 映射并显示应用名称；若读取失败会自动无缝回退至传统 pathleak 遍历。",
                            isOn: $useCSStoreFastScan
                        )
                    }

                    if useCSStoreFastScan {
                        Button {
                            CSStoreEngine.shared.invalidate()
                            let summary = CSStoreEngine.shared.summaryText()
                            Alertinator.shared.alert(title: Bi("应用索引状态", "App Index Status"), body: summary)
                        } label: {
                            HStack(spacing: 12) {
                                ToolIcon(symbol: "arrow.clockwise", tint: .cyan, size: 28)
                                Text(Bi("刷新应用列表缓存", "Refresh App Index Cache"))
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink {
                        BackupsView()
                    } label: {
                        HStack(spacing: 12) {
                            ToolIcon(symbol: "clock.arrow.circlepath", tint: .indigo, size: 28)
                            Text(Bi("全站备份与恢复中心", "Unified Backup & Restore Center"))
                        }
                    }

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            ErosionManager.shared.shouldRespring = true
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ToolIcon(symbol: "arrow.clockwise.circle.fill", tint: Color.accentColor, size: 28)
                            Text(Bi("注销设备 (Respring)", "Respring Device"))
                                .foregroundStyle(.primary)
                        }
                    }

                    Button(role: .destructive) {
                        promptGlobalFactoryRestore()
                    } label: {
                        HStack(spacing: 12) {
                            ToolIcon(symbol: "arrow.counterclockwise.circle.fill", tint: .red, size: 28)
                            Text("一键恢复原机出厂参数")
                                .foregroundStyle(.red)
                        }
                    }
                } header: {
                    Text(Bi("设备操作与原厂恢复", "Device Actions & Factory Restore"))
                } footer: {
                    Text(Bi("恢复出厂参数将还原已验证的 MobileGestalt 原厂备份，并一并清除锁屏文字、铭牌与电话拨号盘修改。", "Restores verified factory MobileGestalt backup and clears Lock Screen text, asset tag, and Phone keypad themes."))
                }

                Section(Bi("关于与开源致谢", "About & Credits")) {
                    Button {
                        if let url = URL(string: "https://github.com/Su-cyber-art/ErosionX") {
                            openURL(url)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ToolIcon(symbol: "chevron.left.forwardslash.chevron.right", tint: .gray, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Bi("GitHub 开源仓库", "GitHub Repository"))
                                    .foregroundStyle(.primary)
                                Text("github.com/Su-cyber-art/ErosionX · GPL-3.0")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    NavigationLink {
                        OpenSourceCreditsView()
                    } label: {
                        HStack(spacing: 12) {
                            ToolIcon(symbol: "heart.text.square.fill", tint: .pink, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Bi("开源致谢与参考项目", "Open-Source Credits & Projects"))
                                Text(Bi("上游仓库、漏洞研究者与社区贡献名单", "Upstream projects, exploit researchers & contributors"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Text("21")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(18)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                activeTokenCount = GXSandboxToken.activeTokenPaths().count
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("关闭", symbol: "xmark")
                    }
                }
            }
        }
        .id(langMgr.refreshID)
        .environment(\.locale, langMgr.effectiveLocale)
    }

    private func promptGlobalFactoryRestore() {
        Alertinator.shared.alert(
            title: "确认一键恢复原机出厂参数？",
            body: MGMsg.globalFactoryRestoreConfirm,
            actionLabel: "确认恢复出厂参数",
            action: {
                switch mgExecuteFactoryRestore(alsoResetConfigAndKeypad: true) {
                case .restoredSuccessfully(let details):
                    Haptic.shared.play(.soft)
                    Alertinator.shared.alert(
                        title: "已恢复原机出厂参数！",
                        body: details,
                        actionLabel: "立即注销",
                        action: {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                ErosionManager.shared.shouldRespring = true
                            }
                        }
                    )
                case .blockedNeedsCleanRebuild(let title, let reason):
                    Alertinator.shared.alert(
                        title: title,
                        body: reason,
                        actionLabel: "重建系统纯净原厂缓存",
                        action: {
                            switch mgExecuteCleanCacheRebuild(alsoResetConfigAndKeypad: true) {
                            case .success:
                                Alertinator.shared.alert(
                                    title: "已准备原厂缓存重建！",
                                    body: MGMsg.mgResetComp,
                                    showCancel: false,
                                    actionLabel: "退出并手动重启",
                                    action: { exitinator() }
                                )
                            case .failure(let err):
                                Alertinator.shared.alert(title: "重建缓存失败！", body: err.localizedDescription)
                            }
                        }
                    )
                case .failed(let reason):
                    Alertinator.shared.alert(title: "恢复原机出厂参数失败！", body: reason)
                }
            }
        )
    }
}

private struct OpenSourceCreditsView: View {
    var body: some View {
        List {
            Section(Bi("上游融合基座", "Core Upstream Foundations")) {
                LinkCreditCell(
                    symbol: "shield.lefthalf.filled.badge.checkmark",
                    tint: Color.accentColor,
                    name: "Kianuni — Erosion-CN",
                    description: Bi("防白苹果原位写入、双金库备份、开屏嗅探锁死、深水区瘦身、原生铃声直写与 AI 准入联检基座", "Bootloop-safe MobileGestalt engine, dual-vault backup, ad sniffer, deep slimming, ringtones & AI tri-check"),
                    url: "https://github.com/Kianuni/Erosion-CN"
                )
                LinkCreditCell(
                    symbol: "bolt.shield.fill",
                    tint: .indigo,
                    name: "huamidev — GestaltX",
                    description: Bi("Splork 路由、LiveContainer 保护、沙盒令牌、视频壁纸、启动图与音频库", "Splork route, LiveContainer protection, Sandbox Token, video wallpapers, launch images & audio"),
                    url: "https://github.com/huami1314/GestaltX"
                )
                LinkCreditCell(
                    symbol: "sparkles.rectangle.stack",
                    tint: .purple,
                    name: "huamidev — Facet",
                    description: Bi("钱包卡面、状态栏覆盖、液态玻璃、通话录音静音、AirDrop 永久开放、手表跨版配对、图标角标与 cfprefsd 安全偏好引擎", "Wallet card face, Status Bar, Liquid Glass, call tone silence, AirDrop, Watch pairing, icons/badges & cfprefsd PlistStore"),
                    url: "https://github.com/huami1314/Facet"
                )
                LinkCreditCell(
                    symbol: "battery.100percent.bolt",
                    tint: .green,
                    name: "huamidev — BattLab",
                    description: Bi("纯只读 Analytics 电池遥测、45 天容量与电量区间趋势图、15 档电芯内阻分布与原装换芯验机审计", "Read-only Analytics battery lab, 45-day trend charts, 15-bucket Ra impedance & authenticity audit"),
                    url: "https://github.com/huami1314/BattLab"
                )
            }

            Section(Bi("核心开发者与漏洞研究", "Original Authors & Security Research")) {
                LinkCreditCell(image: Image("lunginspector"), name: "lunginspector", description: "主要开发者与项目维护者", url: "https://github.com/lunginspector")
                LinkCreditCell(image: Image("forcequit"), name: "forcequit", description: "worse_query 沙盒逃逸漏洞作者", url: "https://github.com/forcequitOS")
                LinkCreditCell(image: Image("0xjohnny"), name: "0xjohnny", description: "worse_query 沙盒逃逸漏洞作者", url: "https://github.com/0xjohnnydev")
                LinkCreditCell(image: Image("skadz108"), name: "Skadz", description: "漏洞集成、后端核心功能与项目维护", url: "https://github.com/skadz108")
                LinkCreditCell(image: Image("rooootdev"), name: "rooootdev", description: "多项后端组件支持", url: "https://github.com/rooootdev")
                LinkCreditCell(image: Image("neonmodder123"), name: "neonmodder123", description: "WebView 免越狱注销方案作者", url: "https://github.com/neonmodder123")
            }

            Section(Bi("关键技术参考与社区贡献", "Technical References & Contributors")) {
                LinkCreditCell(
                    symbol: "bookmark.fill",
                    tint: .orange,
                    name: "lostfnm & huami1314 — hotd0g / Splork",
                    description: Bi("iOS 26.0 – 27.4 Beta 沙盒书签解析逃逸与单组竞态路由", "iOS 26.0 – 27.4 Beta VoiceShortcuts bookmark sandbox route"),
                    url: "https://github.com/huami1314/splork"
                )
                LinkCreditCell(
                    symbol: "key.fill",
                    tint: .teal,
                    name: "YangJiiii & rooootdev — blobswap",
                    description: Bi("跨 Bundle ID 沙盒扩展令牌签发与传递机制", "Cross-bundle sandbox extension token helper"),
                    url: "https://github.com/YangJiiii/blobswap"
                )
                LinkCreditCell(
                    symbol: "speaker.slash.fill",
                    tint: .red,
                    name: "LinkPass888 — AirBeep",
                    description: Bi("通话录音披露提示音静音路径与静音音频资产", "Call recording disclosure tone silence paths & assets"),
                    url: "https://github.com/LinkPass888/AirBeep"
                )
                LinkCreditCell(
                    symbol: "wand.and.stars",
                    tint: .pink,
                    name: "leminlimez — Pocket Poster / Nugget / CarCanvas",
                    description: Bi("VideoCAML 动态视频壁纸、状态栏覆盖结构与 CarPlay .cpbitmap 壁纸方案 (GPLv3)", "VideoCAML video wallpapers, StatusBar override structs & CarPlay .cpbitmap engine (GPLv3)"),
                    url: "https://github.com/leminlimez/Nugget"
                )
                LinkCreditCell(
                    symbol: "externaldrive.fill",
                    tint: .blue,
                    name: "kolbicz — WQFiles",
                    description: "LaunchServices CSStore2 (bdsl) 容器快速映射与跨容器只读遥测架构设计参考",
                    url: "https://github.com/kolbicz/WQFiles"
                )
                LinkCreditCell(
                    symbol: "cpu.fill",
                    tint: .cyan,
                    name: "KirbySD",
                    description: "MobileGestalt CacheData 布尔槽位偏移研究思路分享",
                    url: "https://www.v2ex.com/t/1246550"
                )
                LinkCreditCell(
                    symbol: "list.bullet.rectangle.fill",
                    tint: .mint,
                    name: "PoomSmart — MGKeys",
                    description: "MobileGestalt 混淆键值映射表维护与整理",
                    url: "https://github.com/PoomSmart/MGKeys"
                )
            }

            Section(Bi("更多开源生态项目 (Kianuni)", "Companion Open-Source Projects (Kianuni)")) {
                LinkCreditCell(
                    symbol: "apple.intelligence",
                    tint: .purple,
                    name: "AppleFlow",
                    description: "零 MitM 的 Apple 智能、PCC 与中文 Siri 极简分流方案 & 在线配置体检台",
                    url: "https://github.com/Kianuni/AppleFlow"
                )
                LinkCreditCell(
                    symbol: "checkmark.shield.fill",
                    tint: .teal,
                    name: "WQGuard",
                    description: "100% 只读开源的 iOS 沙盒越权检测、侧载 IPA 审查与固件 CVE 防护工具",
                    url: "https://github.com/Kianuni/WQGuard"
                )
                LinkCreditCell(
                    symbol: "sparkles.tv.fill",
                    tint: Color.accentColor,
                    name: "Camlo · 开幕",
                    description: "免电脑一键换上滑动解锁变身、裸眼 3D 与动态锁屏壁纸",
                    url: "https://github.com/Kianuni/Camlo"
                )
                LinkCreditCell(
                    symbol: "creditcard.and.123",
                    tint: .blue,
                    name: "Enkard",
                    description: "纯离线、零云同步、绑定 Secure Enclave 的 iPhone 银行级加密卡包",
                    url: "https://github.com/Kianuni/Enkard"
                )
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("开源致谢与参考项目", "Open-Source Credits"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
