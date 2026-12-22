//
//  ContentView.swift
//  Erosion
//
//  Created by lunginspector on 8/14/26.
//

import SwiftUI


struct ContentView: View {
    @AppStorage("ogMachineName") var ogMachineName = ""
    @AppStorage("ErosionX.access.route.v1") private var selectedRouteRaw: Int = Int(GXAccessRoute.auto.rawValue)
    @EnvironmentObject var mgr: ErosionManager
    @ObservedObject private var stagingVault = APFSStagingVault.shared
    @State private var showSettings = false
    
    var body: some View {
        NavigationStack {
            List {
                if isWorseQueryPatchedOS() {
                    let forcedWorseQuery = (GXAccessRoute(rawValue: selectedRouteRaw) ?? .auto) == .worseQuery
                    Section {
                        CompactAlert(
                            title: forcedWorseQuery
                                ? Bi("当前强制选择了 worse_query (iOS 27.3+ 已修补)", "worse_query Forced on iOS 27.3+ (Patched)")
                                : Bi("已启用 splork 路由 (iOS 27.3+)", "splork Route Active (iOS 27.3+)"),
                            symbol: forcedWorseQuery ? "exclamationmark.triangle.fill" : "bolt.shield.fill",
                            text: forcedWorseQuery
                                ? Bi(
                                    "当前系统已修补 worse_query，请在「漏洞路由与沙盒令牌」中切换回 Auto 或 splork 以恢复完整读写能力。",
                                    "worse_query is patched on this OS; switch Exploit Route back to Auto or splork for full access."
                                )
                                : Bi(
                                    "当前系统已修补 worse_query，ErosionX 已自动切换至 splork 路由，完整支持 iOS 26.0 – 27.4 Beta 读写访问。",
                                    "worse_query is patched on this OS; ErosionX automatically switched to the splork route (supports iOS 26.0 – 27.4 Beta)."
                                ),
                            color: forcedWorseQuery ? .orange : .blue
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                if isRunningInLiveContainer() {
                    let lcSafe = GXMGTokenAccess.hasSafeAppGroupForCurrentOS() || !GXSandboxToken.activeTokenPaths().isEmpty
                    Section {
                        CompactAlert(
                            title: Bi("运行于 LiveContainer", "Running in LiveContainer"),
                            symbol: "shippingbox.circle.fill",
                            text: lcSafe
                                ? Bi(
                                    "已自动保护 LiveContainer 活动证书容器，当前已检测到安全可用的 App Group 或沙盒令牌。",
                                    "LiveContainer's active certificate App Group is protected; a safe group or sandbox token is ready."
                                )
                                : Bi(
                                    "iOS 27.3+ 已拒绝覆盖宿主活动容器以保护证书。请为 LiveContainer 额外签入一个未使用的空 App Group、在设置中导入 blobswap 令牌，或独立侧载安装。",
                                    "Protected host container on iOS 27.3+. Add an extra unused App Group to LiveContainer, import a blobswap token, or install standalone."
                                ),
                            color: lcSafe ? .blue : .orange
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                if stagingVault.activeStagedItemsCount > 0 {
                    Section {
                        CompactAlert(
                            title: Bi(
                                "暂存舱有 \(stagingVault.activeStagedItemsCount) 份待还原数据",
                                "\(stagingVault.activeStagedItemsCount) Snapshot(s) Awaiting Restore"
                            ),
                            symbol: "externaldrive.badge.exclamationmark",
                            text: Bi(
                                "完成还原前请勿卸载本应用。",
                                "Do not uninstall ErosionX before restoring your staged app data."
                            ),
                            color: .orange
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)

                        NavigationLink(destination: AppDataBackupView()) {
                            Label(
                                Bi("前往存档管理还原", "Open Save Manager to Restore"),
                                systemImage: "bolt.shield.fill"
                            )
                            .foregroundStyle(.orange)
                            .fontWeight(.semibold)
                        }
                    }
                }

                Section {
                    LogView()
                        .modifier(TerminalPlatter())
                } header: {
                    HeaderLabel("运行日志", symbol: "apple.terminal")
                } footer: {
                    Text("v\(AppInfo.appVersion) (Build \(AppInfo.appBuild)) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) (\(buildNumber())) · \(machineName())")
                }
                
                Section {
                    Button("注销设备 (Respring)") {
                        mgr.shouldRespring = true
                    }
                    Button {
                        promptGlobalFactoryRestore()
                    } label: {
                        Label("一键恢复原机出厂参数", systemImage: "arrow.counterclockwise.shield.fill")
                    }
                } header: {
                    HeaderLabel("快捷操作", symbol: "gearshape")
                } footer: {
                    Text(Bi("恢复出厂参数将还原原厂备份，并一并清除锁屏文字、铭牌与拨号盘修改。", "Restores factory MobileGestalt backup and clears lock-screen text, asset tag, and keypad themes."))
                }
            }
            .navigationTitle("ErosionX")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("设置", systemImage: "gear")
                            .labelStyle(.iconOnly)
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .onAppear {
                if ogMachineName.isEmpty {
                    ogMachineName = machineName()
                }
            }
        }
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
                        action: { mgr.shouldRespring = true }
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

#Preview {
    ContentView()
}
