//
//  ErosionApp.swift
//  Erosion
//
//  Created by lunginspector on 8/14/26.
//

import SwiftUI
import Combine
import UniformTypeIdentifiers

let device = UIDevice.current
let fm = FileManager.default
var weOnADebugBuild = false
var pipe = Pipe()
var sema = DispatchSemaphore(value: 0)

@main
struct ErosionApp: App {
    @StateObject private var mgr = ErosionManager.shared
    @StateObject private var langMgr = LocalizationManager.shared
    @StateObject private var facetAppModel = AppModel()
    @StateObject private var facetSpringBoard = SpringBoardModel()
    @StateObject private var facetStatusBar = StatusBarModel()
    @StateObject private var facetTones = ToneModel()
    @StateObject private var facetIconTheme = IconThemeModel()
    @StateObject private var facetBadges = BadgeModel()
    @StateObject private var facetHomeOrganizer = HomeOrganizerModel()
    @AppStorage("ogMachineName") private var ogMachineName = ""
    @State private var currentTab = 0
    @State private var didBootstrapLogs = false
    
    init() {
        UserDefaults.standard.register(defaults: [
            "mgWriteAtomically": true,
            "maxInode": 15000000
        ])
        if !UserDefaults.standard.bool(forKey: "mgAtomicDefaultMigrated") {
            UserDefaults.standard.set(true, forKey: "mgWriteAtomically")
            UserDefaults.standard.set(true, forKey: "mgAtomicDefaultMigrated")
        }
        GXSandboxToken.consumeSavedTokens()
        Hotd0g.consumeSavedTokens()
        
        setvbuf(stdout, nil, _IONBF, 0)
        dup2(pipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        
        // fix file picker
        let fixMethod = class_getInstanceMethod(UIDocumentPickerViewController.self, #selector(UIDocumentPickerViewController.fix_init(forOpeningContentTypes:asCopy:)))!
        let origMethod = class_getInstanceMethod(UIDocumentPickerViewController.self, #selector(UIDocumentPickerViewController.init(forOpeningContentTypes:asCopy:)))!
        method_exchangeImplementations(origMethod, fixMethod)
        
        #if DEBUG
        weOnADebugBuild = true
        #else
        weOnADebugBuild = false
        #endif
    }
    
    var body: some Scene {
        WindowGroup {
            TabView(selection: $currentTab) {
                Tab(Bi("主页", "Home"), systemImage: "house", value: 0) {
                    HomeView()
                }
                Tab(Bi("文件", "Files"), systemImage: "folder", value: 1) {
                    FMRootView()
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .sheet(isPresented: $mgr.showConsole) {
                ConsoleDrawerSheet()
            }
            .sheet(isPresented: $mgr.showSettings) {
                SettingsView()
            }
            .id(langMgr.refreshID)
            .environment(\.locale, langMgr.effectiveLocale)
            .environmentObject(mgr)
            .environmentObject(facetAppModel)
            .environmentObject(facetSpringBoard)
            .environmentObject(facetStatusBar)
            .environmentObject(facetTones)
            .environmentObject(facetIconTheme)
            .environmentObject(facetBadges)
            .environmentObject(facetHomeOrganizer)
            .onReceive(NotificationCenter.default.publisher(for: .facetTriggerRespring)) { _ in
                _ = RespringBridge.consumePending()
                mgr.shouldRespring = true
            }
            .onOpenURL { url in
                if url.scheme == "erosionx" && url.host == "databridge" {
                    currentTab = 0
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        NotificationCenter.default.post(name: .openDataBridgeFromIsland, object: nil)
                    }
                }
            }
            .onAppear {
                AgentBridgeServer.shared.cleanupOrphanedLiveActivitiesIfStopped()
                if RespringBridge.consumePending() {
                    mgr.shouldRespring = true
                }
                if ogMachineName.isEmpty {
                    ogMachineName = machineName()
                }
                guard !didBootstrapLogs else { return }
                didBootstrapLogs = true
                pipe.fileHandleForReading.readabilityHandler = { fh in
                    let data = fh.availableData
                    
                    if data.isEmpty {
                        fh.readabilityHandler = nil
                        sema.signal()
                        return
                    }
                    
                    guard let text = String(data: data, encoding: .utf8) else {
                        return
                    }
                    
                    DispatchQueue.main.async {
                        mgr.logOutput.append(text)
                    }
                }
                print("")
                print("[*] ErosionX v\(AppInfo.appVersion) (\(build))")
                print(L("[*] 运行环境：\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)，设备标识符：\(machineName()) (\(buildNumber()))"))
                if !isSupported() && !weOnADebugBuild {
                    Alertinator.shared.alert(title: L("当前 \(device.systemName) 版本暂不支持！"), body: AppMsg.unsupported, showCancel: false, actionLabel: "退出", action: { exitinator() })
                }
                group = wq.getAppGroup()
                print(L("(access) 当前路由：\(wq.effectiveRouteSummary()) · App Group：\(group)"))
                if isRunningInLiveContainer() {
                    print(LocalizationManager.isEnglish
                        ? "[!] (lc) Running inside LiveContainer: active certificate App Group is protected automatically."
                        : "[!] (lc) 当前运行在 LiveContainer 内：宿主活动证书 App Group 已启用防覆盖保护。")
                }
            }
            .overlay {
                if mgr.shouldRespring {
                    RespringView()
                        .brightness(-1.0)
                        .ignoresSafeArea()
                }
            }
        }
    }
}

extension UIDocumentPickerViewController {
    @objc func fix_init(forOpeningContentTypes contentTypes: [UTType], asCopy: Bool) -> UIDocumentPickerViewController {
        return fix_init(forOpeningContentTypes: contentTypes, asCopy: true)
    }
}
