//
//  GestaltView.swift
//  Erosion
//
//  Created by lunginspector on 8/14/26.
//

import SwiftUI

import UniformTypeIdentifiers

struct GestaltView: View {
    @EnvironmentObject private var mgr: ErosionManager
    @StateObject private var store = GestaltStore.shared
    @AppStorage("mgOverrideGates") private var mgOverrideGates = false
    @AppStorage("mgWriteAtomically") private var mgWriteAtomically = true
    @AppStorage("autoRespring") var autoRespring = false
    @AppStorage("hasShownSheet") private var hasShownSheet = false
    @Environment(\.dismiss) private var dismiss
    
    @State private var mgSubtype = 0
    @State private var mgOgSubtype = 0
    @State private var mgOgDeviceName = ""
    @State private var mgEnableDeviceName = false
    @AppStorage("mgDeviceName") private var mgDeviceName = ""
    @AppStorage("ogMachineName") private var ogMachineName = ""
    @AppStorage("showRegionTweak") private var showRegionTweak = false
    @AppStorage("showCustomKeys") private var showCustomKeys = false
    @AppStorage("mgCustKeyArray") var customKeys: [MGCustomKey] = []
    @State private var mgProductType = ""
    
    @State private var showInfoSheet = false
    @State private var pendingPreviewAfterInfoSheet = false
    @State private var idiotButtonTimerComplete = false
    @State private var mgBaselineDict: NSDictionary = [:]
    @State private var diffPreviewPayload: MGDiffPreviewPayload? = nil
    @State private var showInspectorSheet = false
    @State private var hasLoadedInitialData = false
    @State private var hasPromptedBuildMismatch = false
    @State private var hasWriteAccess = false
    @State private var showBackupImporter = false
    @State private var dualVaultReady = false

    private struct MGDiffPreviewPayload: Identifiable {
        let id = UUID()
        let diffs: [MGDiffItem]
        let candidate: NSMutableDictionary
    }
    
    var body: some View {
        List {
                Section {
                    NavigationLink {
                        MGInspectorView(store: store)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "waveform.path.ecg.rectangle.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Bi("生效状态与键值探针", "Live Status & Key Inspector"))
                                    .font(.subheadline.weight(.semibold))
                                Text(Bi("对比当前配置与系统实时生效值", "Compare staged settings with live OS values"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    HStack(spacing: 10) {
                        Image(systemName: dualVaultReady ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                            .font(.title3)
                            .foregroundStyle(dualVaultReady ? Color.green : Color.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Bi("原厂安全备份", "Factory Backup"))
                                .font(.subheadline.weight(.semibold))
                            Text(dualVaultReady ? Bi("已备份（卸载重装不丢失）", "Saved (persists across reinstalls)") : Bi("已保存在本地", "Saved locally"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            promptFactoryRestore()
                        } label: {
                            Text("一键恢复原厂")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.orange.opacity(0.16), in: Capsule())
                                .foregroundStyle(Color.orange)
                        }
                        .buttonStyle(.plain)
                        .disabled(!hasWriteAccess && !weOnADebugBuild)
                    }
                    .padding(.vertical, 2)
                }
                Section {
                    if mgOverrideGates {
                        HStack {
                            Picker("屏幕子类型", selection: $mgSubtype) {
                                Text("原始默认 (\(mgOgSubtype))").tag(mgOgSubtype)
                                if mgOgSubtype != 2436 {
                                    if isDynamIslandHD() && doubleSysVrs() < 19.0 {
                                        Text("禁用灵动岛 (2436)").tag(2436)
                                    } else if isHomeButtonHD() {
                                        Text("iPhone X 全面屏手势 (2436)").tag(2436)
                                    }
                                }
                                if mgOgSubtype != 2556 {
                                    Text("iPhone 14 Pro / 15 Pro (2556)").tag(2556)
                                }
                                if mgOgSubtype != 2796 {
                                    Text("iPhone 14 Pro Max / 15 Pro Max (2796)").tag(2796)
                                }
                                if doubleSysVrs() >= 18.0 {
                                    if mgOgSubtype != 2622 {
                                        Text("iPhone 16 Pro / 17 Pro (2622)").tag(2622)
                                    }
                                    if mgOgSubtype != 2868 {
                                        Text("iPhone 16 Pro Max / 17 Pro Max (2868)").tag(2868)
                                    }
                                }
                                if doubleSysVrs() >= 26.0 && mgOgSubtype != 2736 {
                                    Text("iPhone Air (2736)").tag(2736)
                                }
                                if doubleSysVrs() >= 27.0 && mgOgSubtype != 2670 {
                                    Text("iPhone 18 Pro Max (2670)").tag(2670)
                                }
                            }
                            Spacer()
                            Button {
                                Alertinator.shared.alert(title: L("屏幕子类型说明"), body: MGMsg.subtype)
                            } label: {
                                Image(systemName: "info.circle")
                                    .frame(width: 24, height: 22)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Toggle("自定义机型名称", isOn: $mgEnableDeviceName)
                    if mgEnableDeviceName {
                        TextField("输入自定义机型名称", text: $mgDeviceName)
                    }
                    PlainToggle(L("液态玻璃低功耗渲染（省电模式）"), infoType: .info, infoMessage: MGMsg.liquidGlass, minVrs: 26.0, isOn: store.mgKeyBinding([MGKey.liquidGlassLowPower]))
                } header: {
                    HeaderLabel(L("外观与显示特征"), symbol: "paintbrush.pointed")
                }
                
                if !isDynamIslandHD() || !isAODHD() || !isBootChimeHD() || !isChargeLimitHD() || mgOverrideGates {
                    Section {
                        if !isDynamIslandHD() || mgOverrideGates {
                            PlainToggle(L("启用灵动岛"), minVrs: 19.0, isOn: store.mgKeyBinding([MGKey.island]))
                        }
                        if !isAODHD() || mgOverrideGates {
                            PlainToggle(L("启用全天候显示 (AOD)"), minVrs: 18.0, isOn: store.mgKeyBinding([MGKey.AOD, MGKey.AOTime]))
                            if store.isEnabled([MGKey.AOD]) {
                                PlainToggle(L("启用全天候显示鲜艳度"), minVrs: 18.0, isOn: store.mgKeyBinding([MGKey.AODVibrancy]))
                            }
                        }
                        if !isChargeLimitHD() || mgOverrideGates {
                            let chargeLimBinding = store.mgKeyBinding([MGKey.chargeLim])
                            let chargeLimOn = chargeLimBinding.wrappedValue
                            let unsupportedPMU = !isChargeLimitHD()
                            PlainToggle(
                                L("启用 80% 充电上限"),
                                subtitle: unsupportedPMU
                                    ? (chargeLimOn
                                        ? Bi("旧机型不支持，请关闭并重启恢复", "Unsupported on this model; turn off & reboot")
                                        : Bi("需 iPhone 15 及更新机型", "Requires iPhone 15 or newer"))
                                    : "",
                                infoType: unsupportedPMU ? .warning : .info,
                                infoTitle: Bi("80% 充电上限硬件说明", "80% Charge Limit Hardware Notice"),
                                infoMessage: MGMsg.chargeLimitInfo,
                                minVrs: 17.0,
                                isOn: chargeLimBinding
                            )
                            .disabled(unsupportedPMU && !mgOverrideGates && !chargeLimOn)
                        }
                        if !isBootChimeHD() || mgOverrideGates {
                            PlainToggle(L("启用开机提示音"), isOn: store.mgKeyBinding([MGKey.bootChime]))
                        }
                    } header: {
                        HeaderLabel(L("硬件特性解锁"), symbol: "gearshape")
                    }
                }
                
                Section {
                    let internalGateLocked = store.isEnabled([MGKey.appIntell]) || (isAppleIntellHD() && !mgOverrideGates)
                    PlainToggle(L("启用 Apple 内部安装模式"), infoType: .info, infoMessage: MGMsg.intInstall, isOn: store.mgKeyBinding([MGKey.intInstall]))
                        .disabled(internalGateLocked && !store.isKeyEnabled(MGKey.intInstall))
                    PlainToggle(L("启用内部版本标识 (Internal Build)"), infoType: .info, infoMessage: MGMsg.intBuild, isOn: store.mgKeyBinding([MGKey.intBuild]))
                        .disabled(internalGateLocked && !store.isKeyEnabled(MGKey.intBuild))
                } header: {
                    HeaderLabel(L("内部调试选项"), symbol: "ant")
                } footer: {
                    if isAppleIntellHD() && !mgOverrideGates {
                        Text(Bi("与 Apple 智能冲突，已自动锁定。", "Locked: conflicts with Apple Intelligence."))
                    }
                }
                
                Section {
                    AppleIntelligenceCheckupCard(store: store, hasWriteAccess: hasWriteAccess) {
                        Alertinator.shared.runWhenPresentationIdle {
                            showInspectorSheet = true
                        }
                    }

                    if isIOS27_3Beta1() {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(.orange)
                                .padding(.top, 2)
                            Text(
                                Bi(
                                    "iOS 27.3 beta 1 国行照片消除与相机 Siri 受系统策略拦截，建议使用 iOS 27.2.1。",
                                    "Photos Clean Up & Camera Siri are blocked on CH/A in iOS 27.3 beta 1; iOS 27.2.1 is recommended."
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }

                    PlainToggle(L("启用安全研究设备界面 (SRD UI)"), minVrs: 26.0, isOn: store.mgKeyBinding([MGKey.srd]))
                    if showRegionTweak || mgOverrideGates || store.mgRegionRestrictionsBinding().wrappedValue {
                        PlainToggle(L("解除地区限制（国行 AI / 美版 LL/A）"), isOn: store.mgRegionRestrictionsBinding())
                        if store.mgRegionRestrictionsBinding().wrappedValue {
                            HStack(spacing: 10) {
                                Picker("修改模式", selection: store.mgRegionUnlockModeBinding()) {
                                    Text("完整美版 LL + LL/A").tag(MGRegionUnlockMode.fullUS)
                                    Text(Bi("仅改区域 LL（保留国行双卡兼容）", "Region LL Only (Keep CH/A Dual SIM)")).tag(MGRegionUnlockMode.regionCodeOnly)
                                }
                                Button {
                                    Alertinator.shared.alert(title: L("地区修改模式说明"), body: MGMsg.regionModeInfo)
                                } label: {
                                    Image(systemName: "info.circle")
                                        .frame(width: 24, height: 22)
                                }
                                .buttonStyle(.plain)
                            }
                            if store.currentRegionUnlockMode == .fullUS {
                                HStack {
                                    Text("美版监管型号")
                                    Spacer()
                                    TextField("如 A3473", text: store.mgRegModelBinding())
                                        .multilineTextAlignment(.trailing)
                                        .textInputAutocapitalization(.characters)
                                        .autocorrectionDisabled()
                                }
                            } else {
                                let keptSuffix = store.strVal(forKey: MGKey.regionSysconfig)
                                let keptModel = store.strVal(forKey: MGKey.regModelNumber)
                                let suffixDisplay = keptSuffix.isEmpty ? L("原厂") : keptSuffix
                                let modelDisplay = keptModel.isEmpty ? L("原厂") : keptModel
                                HStack {
                                    Text("保留销售后缀与型号")
                                    Spacer()
                                    Text("\(suffixDisplay) · \(modelDisplay)")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if !isAppleIntellHD() || mgOverrideGates {
                        PlainToggle(
                            L("启用 Apple 智能开关"),
                            subtitle: Bi("含照片消除与手写体合成", "Includes Clean Up & Smart Script"),
                            infoType: .info,
                            infoTitle: L("启用 Apple 智能说明"),
                            infoMessage: MGMsg.appleIntellInfo,
                            minVrs: 18.1,
                            isOn: store.mgKeyBinding(MGKey.appIntellAllKeys)
                        )
                        .onChange(of: store.mgKeyBinding(MGKey.appIntellAllKeys).wrappedValue) { (_, newVal) in
                            if newVal {
                                store.mgPullKeys([MGKey.intBuild, MGKey.intInstall])
                            }
                        }

                        PlainToggle(
                            Bi("Siri AI 模式（免伪装机型）", "Siri AI Mode (No Hardware Spoof)"),
                            subtitle: Bi("写入 SiriMode=2，不篡改硬件身份防 Face ID 失效", "Sets SiriMode=2 without spoofing hardware (keeps Face ID intact)"),
                            infoType: .info,
                            infoTitle: Bi("Siri AI 模式说明", "Siri AI Mode"),
                            infoMessage: Bi(
                                "通过将 SiriMode 设为 2 请求新版 Siri AI 界面，无需伪装 ProductType / 主板 / CPU 硬件标识符，避免旧机型伪装机型后导致面容 ID (Face ID) 与键盘听写失效。实验性标记，端侧模型可用性仍取决于硬件与地区。",
                                "Sets SiriMode to 2 without spoofing ProductType/board/CPU so Face ID and dictation stay working on older devices. Experimental; resource downloads and availability depend on hardware and region."
                            ),
                            minVrs: 26.0,
                            isOn: store.mgSiriAIModeBinding()
                        )
                    }
                    if raveSupported() || mgOverrideGates {
                        let advNativeOn = isAdvAppleIntellHD()
                        let advConflictOn = store.isAdvAppleIntellConflictActive()
                        let translatorBroken = store.isPersonalTranslatorAccidentallyDisabled()
                        if advConflictOn || translatorBroken {
                            PlainToggle(
                                Bi("iOS 27 进阶 AI 实验项", "iOS 27 Advanced AI Flags"),
                                subtitle: Bi("检测到冲突配置，请关闭恢复照片消除", "Conflicting flag active; turn off to fix Clean Up"),
                                infoType: .warning,
                                infoTitle: L("iOS 27 进阶 AI 防呆锁定说明"),
                                infoMessage: MGMsg.advAppleIntell,
                                isOn: store.mgSafeAdvAppleIntellGuardrailBinding()
                            )
                        } else if mgOverrideGates {
                            PlainToggle(
                                Bi("iOS 27 进阶 AI 实验项", "iOS 27 Advanced AI Flags"),
                                subtitle: advNativeOn ? Bi("本机原生支持", "Supported natively") : Bi("已禁用（开启会导致照片消除报错）", "Disabled (breaks Photos Clean Up)"),
                                infoType: .info,
                                infoTitle: L("iOS 27 进阶 AI 能力说明"),
                                infoMessage: MGMsg.advAppleIntell,
                                isOn: .constant(advNativeOn)
                            )
                            .disabled(true)
                        }
                    }
                    if !isAppleIntellHD() || mgOverrideGates {
                        HStack(spacing: 10) {
                            Picker("机型伪装", selection: $mgProductType) {
                                Text("保持默认").tag(ogMachineName)
                                if ogMachineName.contains("Pad") {
                                    if doubleSysVrs() >= 17.4 {
                                        Text("iPad Pro 11 英寸 (M4)").tag("iPad16,3")
                                        Text("iPad Pro 11 英寸 (M4, 蜂窝网络)").tag("iPad16,4")
                                    }
                                    Text("iPad Pro 11 英寸 (第 4 代)").tag("iPad14,3")
                                    Text("iPad Pro 11 英寸 (第 4 代, 蜂窝网络)").tag("iPad14,4")
                                } else {
                                    Text("iPhone 15 Pro").tag("iPhone16,1")
                                    Text("iPhone 15 Pro Max").tag("iPhone16,2")
                                    if doubleSysVrs() >= 18.0 {
                                        Text("iPhone 16").tag("iPhone17,3")
                                        Text("iPhone 16 Plus").tag("iPhone17,4")
                                        Text("iPhone 16 Pro").tag("iPhone17,1")
                                        Text("iPhone 16 Pro Max").tag("iPhone17,2")
                                    }
                                    if doubleSysVrs() >= 19.0 {
                                        Text("iPhone 17").tag("iPhone18,3")
                                        Text("iPhone 17 Pro").tag("iPhone18,1")
                                        Text("iPhone 17 Pro Max").tag("iPhone18,2")
                                        Text("iPhone Air").tag("iPhone18,4")
                                    }
                                    if doubleSysVrs() >= 27.0 {
                                        Text("iPhone 18 Pro").tag("iPhone19,2")
                                        Text("iPhone 18 Pro Max").tag("iPhone19,3")
                                        Text("iPhone Duo").tag("iPhone19,4")
                                    }
                                }
                            }
                            Button {
                                Alertinator.shared.alert(title: L("机型伪装说明"), body: isAppleIntellHD() ? MGMsg.spoofUseless : MGMsg.spoofAI)
                            } label: {
                                Image(systemName: "info.circle")
                                    .frame(width: 24, height: 22)
                            }
                            .buttonStyle(.plain)
                        }

                        if (!ogMachineName.isEmpty && mgProductType != ogMachineName) || ((store.cacheExtra[MGKey.prodType] as? String) != nil && (store.cacheExtra[MGKey.prodType] as? String) != machineName()) {
                            Button {
                                promptHardwareIdentityRestore()
                            } label: {
                                Label(
                                    Bi("仅恢复本机硬件身份（修复 Face ID / 听写）", "Restore Hardware Identity Only (Fix Face ID)"),
                                    systemImage: "faceid"
                                )
                                .foregroundStyle(.orange)
                            }
                        }
                    }
                } header: {
                    HeaderLabel(Bi("地区与 Apple 智能", "Region & Apple Intelligence"), symbol: "flag")
                }

                Section {
                    let greenTeaReady = store.canModifyGreenTeaCache()
                    let wapiReady = store.canModifyWapiCache()
                    if let failReason = store.cacheResolutionFailureReason() {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: "xmark.octagon.fill")
                                    .foregroundStyle(Color.red)
                                Text(Bi("当前固件未匹配动态偏移", "Cache Offset Unavailable"))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.red)
                            }
                            Text(failReason)
                                .font(.caption)
                                .foregroundStyle(Color.red)
                        }
                        .padding(.vertical, 2)
                    }

                    PlainToggle(
                        L("解除国行底层限制（eSIM / FaceTime 音频）"),
                        subtitle: Bi("同时隐藏单应用禁网选项", "Also hides per-app WLAN disable option"),
                        infoType: .info,
                        infoTitle: L("解除国行底层限制说明"),
                        infoMessage: MGMsg.chinaCacheUnlock,
                        isOn: store.mgChinaRestrictionCacheBinding()
                    )
                    .disabled(!greenTeaReady)

                    PlainToggle(
                        L("将“无线局域网”显示为“Wi-Fi”"),
                        subtitle: Bi("同时隐藏 WAPI 与单应用禁网选项", "Also hides WAPI & per-app WLAN option"),
                        infoType: .info,
                        infoTitle: L("无线局域网改 Wi-Fi 重要提示"),
                        infoMessage: MGMsg.wapiToWifi,
                        isOn: store.mgWapiWifiBinding()
                    )
                    .disabled(!wapiReady)
                } header: {
                    HeaderLabel(Bi("国行网络与通信", "Mainland Network & SIM"), symbol: "antenna.radiowaves.left.and.right")
                } footer: {
                    Text(Bi("修改本组开关后需重启手机生效。", "Restart device after applying changes in this section."))
                }

                Section {
                    featureSlotRow(
                        title: Bi("相册与相机混音 (Audio Mix)", "Camera & Photos Audio Mix"),
                        subtitle: Bi("视频编辑四档人声混音", "Four-mode voice mix in video editing"),
                        infoTitle: L("混音 (Audio Mix) 说明"),
                        infoMessage: MGMsg.audioMixInfo,
                        keys: [MGKey.audioMix]
                    )
                    featureSlotRow(
                        title: L("FaceTime 空间音频"),
                        subtitle: "",
                        infoTitle: L("FaceTime 空间音频说明"),
                        infoMessage: MGMsg.spatialFaceTimeInfo,
                        keys: [MGKey.spatialFaceTimeAudio]
                    )
                    spatialAudioRecSlotRow()
                    featureSlotRow(
                        title: Bi("快门零延迟抓拍", "Responsive Shutter"),
                        subtitle: "",
                        infoTitle: L("按下快门瞬间抓拍说明"),
                        infoMessage: MGMsg.responsiveShutterInfo,
                        keys: [MGKey.responsiveShutter]
                    )
                    featureSlotRow(
                        title: Bi("健康高血压趋势通知", "Hypertension Notifications"),
                        subtitle: "",
                        infoTitle: L("高血压趋势评估说明"),
                        infoMessage: MGMsg.hypertensionInfo,
                        keys: [MGKey.hypertensionNotif]
                    )
                } header: {
                    HeaderLabel(Bi("影像与健康", "Camera, Audio & Health"), symbol: "waveform.badge.mic")
                } footer: {
                    Text(Bi("修改本组开关后需重启手机生效。", "Restart device after applying changes in this section."))
                }

                Section {
                    experimentalSlotRuleRow(
                        title: Bi("日版 / 韩版相机快门静音", "JP / KR Camera Shutter Mute"),
                        subtitle: "",
                        infoTitle: L("日韩版相机快门静音（测试特性）"),
                        infoMessage: MGMsg.expShutterMuteInfo,
                        rules: [
                            MGSlotRule(key: MGKey.shutterRelaxation, targetValue: true, required: true),
                            MGSlotRule(key: MGKey.shutterKeyboardMutePreserve, targetValue: false, required: false),
                            MGSlotRule(key: MGKey.shutterLegacyMutePreserve, targetValue: false, required: false)
                        ]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("语音备忘录双麦叠录", "Voice Memos Layered Recording"),
                        subtitle: "",
                        infoTitle: L("高低功耗双麦并发（测试特性）"),
                        infoMessage: MGMsg.expStudioMicsInfo,
                        rules: [MGSlotRule(key: MGKey.concurrentHPLPMics, targetValue: true)]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("相册新一代色调映射与光效", "Next-Gen Photo Tone Mapping"),
                        subtitle: "",
                        infoTitle: L("相册光影与色调映射增强（测试特性）"),
                        infoMessage: MGMsg.expPhotoToneInfo,
                        rules: [
                            MGSlotRule(key: MGKey.photosLocalLight, targetValue: true, required: true),
                            MGSlotRule(key: MGKey.toneMapping, targetValue: true, required: false),
                            MGSlotRule(key: MGKey.hdrDeferredProcessing, targetValue: true, required: false)
                        ]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("相机超取景框与广色域立体声", "Spatial Over-Capture & Stereo Video"),
                        subtitle: "",
                        infoTitle: L("空间超取景与立体声视频（测试特性）"),
                        infoMessage: MGMsg.expSpatialStereoInfo,
                        rules: [
                            MGSlotRule(key: MGKey.spatialOverCapture, targetValue: true, required: true),
                            MGSlotRule(key: MGKey.stereoAudioRec, targetValue: true, required: false),
                            MGSlotRule(key: MGKey.p3VideoRec, targetValue: true, required: false)
                        ]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("相机控制滑动变焦面板", "Camera Control Slide & Haptics UI"),
                        subtitle: "",
                        infoTitle: L("相机控制完整交互包（测试特性）"),
                        infoMessage: MGMsg.expCamControlInfo,
                        rules: [
                            MGSlotRule(key: MGKey.camButton, targetValue: true, required: true),
                            MGSlotRule(key: MGKey.touchSensitiveCamControl, targetValue: true, required: false),
                            MGSlotRule(key: MGKey.hardwareDetents, targetValue: true, required: false),
                            MGSlotRule(key: MGKey.cameraHaptics, targetValue: true, required: false)
                        ]
                    )

                    let legacyBatteryRules = [
                        MGSlotRule(key: MGKey.legacyBatteryInfo, targetValue: true, required: true),
                        MGSlotRule(key: MGKey.legacyDynamicEndOfCharge, targetValue: true, required: false)
                    ]
                    let legacyBatteryExtendedInfo = MGMsg.expLegacyBatteryInfo + (LocalizationManager.isEnglish
                        ? "\n\nNote: iPhone 15+ and modern iPads natively show Battery Cycle Count and Manufacture Date in Settings → Battery → Battery Health."
                        : "\n\n提示：iPhone 15 及更新机型（以及新款 iPad）已在系统「设置 → 电池 → 电池健康」原生内置循环次数与生产日期。")
                    if isNativeBatteryCycleInfoHD() && !mgOverrideGates {
                        let legacyBatteryBinding = store.mgSlotRulesBinding(legacyBatteryRules)
                        if legacyBatteryBinding.wrappedValue {
                            PlainToggle(
                                Bi("旧机型显示电池循环与生产日期", "Battery Cycle & Manufacture Date"),
                                subtitle: Bi("本机系统已原生内置，建议关闭", "Built-in natively on this model; turn off"),
                                infoType: .info,
                                infoTitle: L("旧机型电池健康详情（测试特性）"),
                                infoMessage: legacyBatteryExtendedInfo,
                                isOn: legacyBatteryBinding
                            )
                        } else {
                            PlainToggle(
                                Bi("旧机型显示电池循环与生产日期", "Battery Cycle & Manufacture Date"),
                                subtitle: Bi("本机原生支持", "Supported natively"),
                                infoType: .info,
                                infoTitle: L("旧机型电池健康详情（测试特性）"),
                                infoMessage: legacyBatteryExtendedInfo,
                                isOn: .constant(false)
                            )
                            .disabled(true)
                        }
                    } else {
                        experimentalSlotRuleRow(
                            title: Bi("旧机型显示电池循环与生产日期", "Battery Cycle & Manufacture Date"),
                            subtitle: "",
                            infoTitle: L("旧机型电池健康详情（测试特性）"),
                            infoMessage: legacyBatteryExtendedInfo,
                            rules: legacyBatteryRules
                        )
                    }

                    experimentalSlotRuleRow(
                        title: Bi("户外高亮息屏显示", "High-Brightness Outdoor AOD"),
                        subtitle: Bi("非高刷屏耗电较高", "Higher battery drain on 60Hz displays"),
                        infoTitle: L("户外高亮 AOD（测试特性）"),
                        infoMessage: MGMsg.expHighLumAODInfo,
                        rules: [
                            MGSlotRule(key: MGKey.highLuminanceAOD, targetValue: true, required: true),
                            MGSlotRule(key: MGKey.aodFlipbook, targetValue: true, required: false)
                        ]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("CarPlay Ultra 车载界面", "CarPlay Ultra"),
                        subtitle: "",
                        infoTitle: L("CarPlay Ultra（测试特性）"),
                        infoMessage: MGMsg.expCarPlay2Info,
                        rules: [MGSlotRule(key: MGKey.carPlay2, targetValue: true)]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("120Hz 触控采样上报", "120Hz Touch Sampling"),
                        subtitle: Bi("不改变 60Hz 屏幕显示刷新率", "Does not change 60Hz display refresh rate"),
                        infoTitle: L("120Hz 触控采样投递（测试特性）"),
                        infoMessage: MGMsg.expTouch120Info,
                        rules: [MGSlotRule(key: MGKey.touchDelivery120Hz, targetValue: true)]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("AirPods 听力辅助与助听模式", "AirPods Hearing Aid & EQ"),
                        subtitle: "",
                        infoTitle: L("临床听力与助听器模式（测试特性）"),
                        infoMessage: MGMsg.expHearingAidInfo,
                        rules: [
                            MGSlotRule(key: MGKey.hearingAidEQ, targetValue: true, required: true),
                            MGSlotRule(key: MGKey.hearingAidLE, targetValue: true, required: false),
                            MGSlotRule(key: MGKey.hearingAidPowerRed, targetValue: true, required: false)
                        ]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("睡眠呼吸暂停风险检测", "Sleep Apnea Notifications"),
                        subtitle: "",
                        infoTitle: L("睡眠呼吸暂停检测（测试特性）"),
                        infoMessage: MGMsg.expSleepApneaInfo,
                        rules: [MGSlotRule(key: MGKey.breathingDisturbances, targetValue: true)]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("解除美版血氧功能限制", "Unlock US Blood Oxygen"),
                        subtitle: Bi("仅美版受限机型需要开启", "Only needed on US-restricted models"),
                        infoTitle: L("解除美版血氧限制（测试特性）"),
                        infoMessage: MGMsg.expUSBloodOxygenInfo,
                        rules: [MGSlotRule(key: MGKey.usBloodOxygen, targetValue: false)]
                    )

                    experimentalSlotRuleRow(
                        title: Bi("户外极限运动与日光时长统计", "Workout Ultra & Daylight Tracking"),
                        subtitle: "",
                        infoTitle: L("极限运动与日光监测（测试特性）"),
                        infoMessage: MGMsg.expWorkoutUltraInfo,
                        rules: [
                            MGSlotRule(key: MGKey.workoutUltra, targetValue: true, required: true),
                            MGSlotRule(key: MGKey.timeInDaylight, targetValue: true, required: false)
                        ]
                    )

                    if store.isSiriHubConflictActive() || mgOverrideGates {
                        PlainToggle(
                            Bi("Siri 家居中枢路由", "Siri Home Hub Routing"),
                            subtitle: store.isSiriHubConflictActive()
                                ? Bi("会导致 Siri 卡死，请关闭并重启", "Freezes Siri on iPhone/iPad; turn off & reboot")
                                : Bi("已禁用（仅家居中枢适用）", "Disabled (Home Hub only)"),
                            infoType: .warning,
                            infoTitle: L("端侧 Siri Hub 防呆锁定说明"),
                            infoMessage: MGMsg.expSiriHubInfo,
                            isOn: store.mgSafeSiriHubGuardrailBinding()
                        )
                        .disabled(!store.isSiriHubConflictActive())
                    }
                } header: {
                    HeaderLabel(Bi("实验特性", "Experimental"), symbol: "flask")
                } footer: {
                    Text(Bi("效果因机型与系统版本而异，点击右侧图标可查看详情，修改后需重启生效。", "Results vary by device; tap the info icon for details and restart to apply."))
                }
                
                Section {
                    if !isCrashDectHD() || mgOverrideGates {
                        PlainToggle(L("车祸检测设置项"), isOn: store.mgKeyBinding([MGKey.crashDet]))
                    }
                    if !isPWMHD() || mgOverrideGates {
                        PlainToggle(L("PWM 调光开关"), minVrs: 19.0, isOn: store.mgKeyBinding([MGKey.pwm]))
                    }
                    if ogMachineName.contains("iPhone") || mgOverrideGates {
                        PlainToggle(L("Apple Pencil 设置项"), isOn: store.mgKeyBinding([MGKey.appPencil]))
                    }
                    if !isCamControlHD() || mgOverrideGates {
                        PlainToggle(L("相机控制按键设置项"), minVrs: 18.0, isOn: store.mgKeyBinding([MGKey.camButton, MGKey.grapPefr]))
                    }
                    if !isActionButtonHD() || mgOverrideGates {
                        PlainToggle(L("操作按钮 (Action Button)"), minVrs: 17.0, isOn: store.mgKeyBinding([MGKey.actButton]))
                    }
                    if isHomeButtonHD() || mgOverrideGates {
                        PlainToggle(L("轻点唤醒 (Tap to Wake)"), isOn: store.mgKeyBinding([MGKey.tapToWake]))
                    }
                } header: {
                    HeaderLabel(L("系统设置偏好面板"), symbol: "gear")
                }
                
                if machineName().contains("iPad") || mgOverrideGates {
                    Section {
                        PlainToggle(L("启用台前调度 (Stage Manager)"), isOn: store.mgKeyBinding([MGKey.stageMgr]))
                        if !machineName().contains("iPad") {
                            PlainToggle(
                                Bi("启用 iPadOS 界面模式", "iPadOS UI Mode"),
                                subtitle: Bi("已禁用（iOS 26+ 开启会导致重启死循环）", "Disabled (causes bootloop on iOS 26+)"),
                                infoType: .warning,
                                infoMessage: MGMsg.ipadOS,
                                isOn: store.mgTrollPadBinding()
                            )
                            .disabled(!store.mgTrollPadBinding().wrappedValue)
                        }
                    } header: {
                        HeaderLabel(L("iPadOS 多任务特性"), symbol: "ipad")
                    }
                }
            }
            .navigationTitle("MobileGestalt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            store.mgCurrentDict = mgLoadData()
                            Haptic.shared.play(.soft)
                        } label: {
                            Label("放弃未保存修改", systemImage: "arrow.counterclockwise")
                        }
                        
                        Button {
                            promptFactoryRestore()
                        } label: {
                            Label("还原原始备份", systemImage: "xmark")
                        }
                        .disabled(!hasWriteAccess && !weOnADebugBuild)

                        Button {
                            promptHardwareIdentityRestore()
                        } label: {
                            Label(Bi("仅恢复硬件身份（修复 Face ID）", "Restore Hardware Identity (Fix Face ID)"), systemImage: "faceid")
                        }
                        .disabled(!hasWriteAccess && !weOnADebugBuild)
                        
                        Button(role: .destructive) {
                            Alertinator.shared.alert(title: L("确定要彻底重建原厂 MobileGestalt 缓存吗？"), body: MGMsg.mgReset, actionLabel: L("确认重建"), action: {
                                switch mgExecuteCleanCacheRebuild() {
                                case .success:
                                    Alertinator.shared.alert(title: L("已准备原厂缓存重建！"), body: MGMsg.mgResetComp, showCancel: false, actionLabel: L("退出并手动重启"), action: { exitinator() })
                                case .failure(let err):
                                    print("(mg) failed to reset mobilegestalt: \(err.localizedDescription)")
                                    Alertinator.shared.alert(title: L("重建缓存失败！"), body: err.localizedDescription)
                                }
                            })
                        } label: {
                            Label("清除并重建缓存", systemImage: "trash")
                        }
                        .disabled(!hasWriteAccess && !weOnADebugBuild)
                        
                        Divider()
                        
                        if showCustomKeys {
                            NavigationLink(destination: CustomKeyView()) {
                                Label("自定义键值", systemImage: "pencil")
                            }
                        }
                        
                        // tweak-specific settings
                        NavigationLink {
                            List {
                                Section {
                                    Button("导出当前 MobileGestalt") {
                                        if let tempURL = makeTemp(MGURL.fsGestaltURL) {
                                            presentShareSheet(with: tempURL)
                                        }
                                    }
                                    Button("导出原始备份 (OriginalGestalt)") {
                                        presentShareSheet(with: MGURL.savedGestaltURL)
                                    }
                                    Button("导入外部原始备份 (.plist)") {
                                        showBackupImporter = true
                                    }
                                    if fm.fileExists(atPath: MGURL.preApplyGestaltURL.path) {
                                        Button("导出上次写入前快照 (PreApply)") {
                                            presentShareSheet(with: MGURL.preApplyGestaltURL)
                                        }
                                    }
                                    Button(Bi("查看本机动态偏移详情", "View Dynamic Cache Offsets")) {
                                        let report = MGCacheDataCoordinator.shared.diagnosticReport(for: store.mgCurrentDict)
                                        Alertinator.shared.alert(title: Bi("本机动态偏移校准", "Dynamic Cache Offsets"), body: report)
                                    }
                                    Button("重新生成原始备份", role: .destructive) {
                                        Alertinator.shared.alert(title: L("警告！"), body: MGMsg.mgResetSavWarn, actionLabel: L("确认覆盖"), action: {
                                            try? fm.removeItem(at: MGURL.savedGestaltURL)
                                            try? fm.removeItem(at: MGURL.savedGestaltSHA256URL)
                                            try? fm.removeItem(at: MGURL.systemVaultGestaltURL)
                                            try? fm.removeItem(at: MGURL.systemVaultSHA256URL)
                                            MGCacheDataCoordinator.shared.clearRecordedBaselines()
                                            store.mgCurrentDict = mgLoadData()
                                        })
                                    }
                                } header: {
                                    HeaderLabel(L("数据备份与导出"), symbol: "loupe")
                                }
                                
                                Section {
                                    PlainToggle(L("显示被隐藏的修改项"), infoType: .warning, infoMessage: MGMsg.hidTweakWarn, isOn: $mgOverrideGates)
                                    Toggle("启用自定义键值功能", isOn: $showCustomKeys)
                                    HStack {
                                        Text("安全原位写入 + 物理刷盘 (F_FULLFSYNC)")
                                        Spacer()
                                        Text("已强制锁定")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    HStack {
                                        Text("跨卸载系统金库冗余备份")
                                        Spacer()
                                        Text(dualVaultReady ? L("已同步锁定") : L("待同步"))
                                            .font(.caption)
                                            .foregroundStyle(dualVaultReady ? Color.green : .secondary)
                                    }
                                } footer: {
                                    Text(Bi("原厂初始备份已启用系统级双冗余保护，应用掉签或卸载重装不会丢失。", "Original factory backup is protected across app reinstalls via dual-vault storage."))
                                }
                            }
                            .navigationTitle("Gestalt 设置")
                            .fileImporter(
                                isPresented: $showBackupImporter,
                                allowedContentTypes: [.propertyList],
                                allowsMultipleSelection: false
                            ) { result in
                                switch result {
                                case .success(let urls):
                                    guard let first = urls.first else { return }
                                    switch mgImportExternalOriginalBackup(from: first) {
                                    case .success(let msg):
                                        Haptic.shared.play(.soft)
                                        store.mgCurrentDict = mgLoadData()
                                        Alertinator.shared.alert(title: L("导入原始备份成功！"), body: msg)
                                    case .failure(let err):
                                        Alertinator.shared.alert(title: L("导入原始备份失败！"), body: err.localizedDescription)
                                    }
                                case .failure(let err):
                                    Alertinator.shared.alert(title: L("选择文件失败"), body: err.localizedDescription)
                                }
                            }
                        } label: {
                            Label("高级设置", systemImage: "gear")
                        }
                    } label: {
                        Label("菜单", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("应用", role: .adaptiveConfirm) {
                        if !hasShownSheet {
                            Alertinator.shared.runWhenPresentationIdle {
                                showInfoSheet = true
                            }
                        } else {
                            prepareApplyPreview()
                        }
                    }
                    .disabled(!hasWriteAccess && !weOnADebugBuild)
                }
            }
            .sheet(isPresented: $showInfoSheet, onDismiss: {
                if pendingPreviewAfterInfoSheet {
                    pendingPreviewAfterInfoSheet = false
                    prepareApplyPreview(isFromSheet: true)
                }
            }) {
                NavigationStack {
                    VStack {
                        InfoSheet(title: L("使用前必读")) {
                            InfoSheetCell(title: L("重要风险提示！"), symbol: "exclamationmark.triangle.fill", context: MGMsg.support)
                                .modifier(SectionPlatter())
                            InfoSheetCell(title: L("Apple 智能与机型伪装"), symbol: "apple.intelligence", context: MGMsg.spoofAI)
                            InfoSheetCell(title: L("iPadOS 界面模式"), symbol: "ipad", context: MGMsg.ipadOS)
                            InfoSheetCell(title: L("解除地区限制（国行解锁）"), symbol: "map", context: MGMsg.region)
                        } button: {
                            Button(idiotButtonTimerComplete ? L("我已知晓，查看变更预览") : L("请阅读上方提示（4 秒）...")) {
                                hasShownSheet = true
                                idiotButtonTimerComplete = false
                                pendingPreviewAfterInfoSheet = true
                                showInfoSheet = false
                            }
                            .buttonStyle(ConfirmButtonStyle())
                            .padding(.horizontal, 30)
                            .padding(.bottom, device.userInterfaceIdiom == .pad ? 25 : 0)
                            .disabled(!idiotButtonTimerComplete)
                        }
                    }
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                            idiotButtonTimerComplete = true
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("取消") {
                                pendingPreviewAfterInfoSheet = false
                                showInfoSheet = false
                                idiotButtonTimerComplete = false
                            }
                        }
                    }
                }
            }
            .sheet(item: $diffPreviewPayload) { payload in
                NavigationStack {
                    List {
                        Section {
                            ForEach(payload.diffs) { item in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.label)
                                        .font(.subheadline.weight(.semibold))
                                    Text(item.keyPath)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("修改前：")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(item.beforeText)
                                            .font(.system(.caption, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("修改后：")
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(Color.accentColor)
                                        Text(item.afterText)
                                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                                            .foregroundStyle(.primary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        } header: {
                            Text("共 \(payload.diffs.count) 项键值变更")
                        } footer: {
                            Text("点击“确认写入”后将自动备份当前缓存、执行原位写入并进行完整读回校验；若校验异常将自动回滚原文件。")
                        }
                    }
                    .navigationTitle("变更对比预览")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("取消") {
                                diffPreviewPayload = nil
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("确认写入") {
                                let candidate = payload.candidate
                                diffPreviewPayload = nil
                                mgCommit(candidate)
                            }
                            .fontWeight(.semibold)
                        }
                    }
                }
            }
            .sheet(isPresented: $showInspectorSheet) {
                NavigationStack {
                    MGInspectorView(store: store)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("关闭") {
                                    showInspectorSheet = false
                                }
                            }
                        }
                }
            }
            .onAppear {
                if ogMachineName.isEmpty {
                    ogMachineName = machineName()
                }
                let isWritable = fm.isWritableFile(atPath: MGURL.fsGestaltURL.path)
                if isWritable {
                    hasWriteAccess = true
                } else {
                    let res = wq.grantAccess(path: MGURL.fsGestaltURL.deletingLastPathComponent().path)
                    hasWriteAccess = res.0 || fm.isWritableFile(atPath: MGURL.fsGestaltURL.path)
                    if !hasWriteAccess {
                        if res.1 == -1 {
                            Alertinator.shared.alert(
                                title: L("缺少 App Group 签名权限（result: -1）"),
                                body: L("当前侧载签名工具剥离了 App Group 容器权限，导致只能读取而无法写入 MobileGestalt。\n\n请更换保留 App Groups 能力的工具重新签名安装（免费个人自签推荐 SideStore / AltStore / Impactor / iLoader；证书重签请确保描述文件勾选了 App Groups 权限，切勿使用默认剥离权限的 Sideloadly 免费签）。")
                            )
                        } else {
                            Alertinator.shared.alert(title: L("获取 MobileGestalt 写入权限失败！"), body: L("错误码：\(res.1)（\(res.2)）。修改将无法保存生效，请尝试重启本应用后再试。"))
                        }
                    }
                }
                if !hasLoadedInitialData {
                    hasLoadedInitialData = true
                    store.mgCurrentDict = mgLoadData()
                } else {
                    dualVaultReady = mgHasSyncedSystemVault()
                }
            }
    }

    @ViewBuilder
    private func spatialAudioRecSlotRow() -> some View {
        let keys = [MGKey.spatialAudioRec]
        let canModify = store.canModifyFeatureSlot(keys)
        let isNativeOn = store.isFeatureSlotNativeEnabled(keys)
        let binding = store.mgFeatureSlotBinding(keys)
        let currentlyOn = binding.wrappedValue

        if isNativeOn && !mgOverrideGates {
            PlainToggle(
                Bi("空间音频录制", "Spatial Audio Recording"),
                subtitle: Bi("本机原生支持", "Supported natively"),
                infoType: .info,
                infoTitle: L("空间音频录制说明"),
                infoMessage: MGMsg.spatialAudioRecInfo,
                isOn: .constant(true)
            )
            .disabled(true)
        } else if !isSpatialAudioRecHD() && !mgOverrideGates {
            PlainToggle(
                Bi("空间音频录制", "Spatial Audio Recording"),
                subtitle: currentlyOn
                    ? Bi("旧机型不支持，请关闭并应用恢复", "Unsupported on <4-mic models; turn off")
                    : Bi("需 iPhone 16 及更新机型", "Requires iPhone 16 or newer"),
                infoType: .warning,
                infoTitle: L("空间音频录制硬件防呆说明"),
                infoMessage: MGMsg.spatialAudioRecInfo,
                isOn: binding
            )
            .disabled(!canModify || !currentlyOn)
        } else {
            PlainToggle(
                Bi("空间音频录制", "Spatial Audio Recording"),
                subtitle: canModify ? Bi("相机与语音备忘录录音室模式", "Camera & Voice Memos Studio mode") : Bi("当前系统不支持", "Unavailable on this OS"),
                infoType: .info,
                infoTitle: L("空间音频录制说明"),
                infoMessage: MGMsg.spatialAudioRecInfo,
                isOn: binding
            )
            .disabled(!canModify)
        }
    }

    @ViewBuilder
    private func featureSlotRow(
        title: String,
        subtitle: String,
        infoTitle: String,
        infoMessage: String,
        keys: [String]
    ) -> some View {
        let canModify = store.canModifyFeatureSlot(keys)
        let isNativeOn = store.isFeatureSlotNativeEnabled(keys)
        if isNativeOn && !mgOverrideGates {
            PlainToggle(
                title,
                subtitle: Bi("本机原生支持", "Supported natively"),
                infoType: .info,
                infoTitle: infoTitle,
                infoMessage: infoMessage,
                isOn: .constant(true)
            )
            .disabled(true)
        } else {
            PlainToggle(
                title,
                subtitle: canModify ? subtitle : Bi("当前系统不支持", "Unavailable on this OS"),
                infoType: .info,
                infoTitle: infoTitle,
                infoMessage: infoMessage,
                isOn: store.mgFeatureSlotBinding(keys)
            )
            .disabled(!canModify)
        }
    }

    @ViewBuilder
    private func experimentalSlotRuleRow(
        title: String,
        subtitle: String,
        infoTitle: String,
        infoMessage: String,
        rules: [MGSlotRule]
    ) -> some View {
        let canModify = store.canModifySlotRules(rules)
        let isNativeSatisfied = store.isSlotRulesNativeSatisfied(rules)
        if isNativeSatisfied && !mgOverrideGates {
            PlainToggle(
                title,
                subtitle: Bi("本机默认已启用", "Enabled by default"),
                infoType: .info,
                infoTitle: infoTitle,
                infoMessage: infoMessage,
                isOn: .constant(true)
            )
            .disabled(true)
        } else {
            PlainToggle(
                title,
                subtitle: canModify ? subtitle : Bi("当前系统不支持", "Unavailable on this OS"),
                infoType: .info,
                infoTitle: infoTitle,
                infoMessage: infoMessage,
                isOn: store.mgSlotRulesBinding(rules)
            )
            .disabled(!canModify)
        }
    }

    private func isCurrentGestaltUnmodifiedComparedToOriginal(currentDict: NSDictionary, ogDict: NSDictionary) -> Bool {
        let curExtra = currentDict["CacheExtra"] as? NSDictionary ?? [:]
        let ogExtra = ogDict["CacheExtra"] as? NSDictionary ?? [:]
        let curProd = curExtra[MGKey.prodType] as? String ?? ""
        let ogProd = ogExtra[MGKey.prodType] as? String ?? currentOriginalMachineName()
        if !curProd.isEmpty && curProd != ogProd && curProd != currentOriginalMachineName() {
            return false
        }
        let knownTweakKeys: [String] = [
            MGKey.regionCode,
            MGKey.regionInfo,
            MGKey.regionSysconfig,
            MGKey.regModelNumber,
            MGKey.liquidGlassLowPower,
            MGKey.island,
            MGKey.AOTime,
            MGKey.AOD,
            MGKey.AODVibrancy,
            MGKey.chargeLim,
            MGKey.bootChime,
            MGKey.intInstall,
            MGKey.intBuild,
            MGKey.srd,
            MGKey.crashDet,
            MGKey.pwm,
            MGKey.appPencil,
            MGKey.camButton,
            MGKey.grapPefr,
            MGKey.actButton,
            MGKey.tapToWake,
            MGKey.stageMgr,
            MGKey.modelNameOuter1,
            MGKey.modelNameOuter2
        ] + MGKey.appIntellAllKeys + MGKey.advAppIntellKeys + MGKey.mediaHealthAllKeys + MGKey.experimentalCacheSlotKeys + MGKey.ipadosCacheEx
        for key in knownTweakKeys {
            if !mgPlistValuesEqual(curExtra[key], ogExtra[key]) {
                return false
            }
        }
        if let curArt = curExtra[MGKey.artwork] as? NSDictionary,
           let ogArt = ogExtra[MGKey.artwork] as? NSDictionary {
            if !mgPlistValuesEqual(curArt["ArtworkDeviceSubType"], ogArt["ArtworkDeviceSubType"]) ||
               !mgPlistValuesEqual(curArt["ArtworkDeviceProductDescription"], ogArt["ArtworkDeviceProductDescription"]) {
                return false
            }
        }
        if case .success((let layout, let curData)) = MGCacheDataCoordinator.shared.resolveValidated(for: currentDict),
           let origFlags = MGCacheDataCoordinator.shared.originalFlags(for: layout, savedOriginalDict: ogDict) {
            let curGT = curData[layout.greenTeaOffset] == 1
            let curNGT = curData[layout.notGreenTeaOffset] == 1
            if curGT != origFlags.greenTea || curNGT != origFlags.notGreenTea {
                return false
            }
            if let wOff = layout.wapiOffset, let origWapi = origFlags.wapi {
                if (curData[wOff] == 1) != origWapi {
                    return false
                }
            }
            for (fKey, fSlot) in layout.featureSlotIndices where layout.validateSingleBooleanSlot(fSlot, in: curData) {
                if let origVal = origFlags.extraSlots?[fKey], (curData[fSlot * 8] == 1) != origVal {
                    return false
                }
            }
        }
        return true
    }
    
    private func mgLoadData() -> NSMutableDictionary {
        do {
            let mgData = try Data(contentsOf: MGURL.fsGestaltURL)
            let preCheck = mgValidatePlistData(mgData)
            guard preCheck.0 else {
                throw preCheck.1
            }
            let vaultOutcome = try mgEnsureOriginalBackupWithVault(liveData: mgData)
            dualVaultReady = mgHasSyncedSystemVault()
            if vaultOutcome.recoveredFromVault {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    Alertinator.shared.alert(
                        title: L("已自动找回原厂初始备份！"),
                        body: L("检测到应用曾卸载重装，已从系统安全金库无损恢复你最初未修改的原厂 MobileGestalt 备份（SHA-256 校验通过）。")
                    )
                }
            } else if let dirtyWarn = vaultOutcome.suspectedDirtyWarning {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    Alertinator.shared.alert(
                        title: L("首次备份异常状态提示"),
                        body: L("\(dirtyWarn)\n\n当前系统状态已被保存为初始备份。若希望获取 100% 纯净原厂基线，可在右上角菜单选择「清除并重建缓存」并重启，或在「高级设置」导入你之前保存的原厂备份。")
                    )
                }
            }
            
            guard let ogDict = NSDictionary(contentsOf: MGURL.savedGestaltURL),
                  let ogCacheExtra = ogDict["CacheExtra"] as? NSDictionary,
                  let ogArtwork = ogCacheExtra[MGKey.artwork] as? NSDictionary else {
                throw L("无法从 MobileGestalt 读取原始硬件配置")
            }
            
            mgOgSubtype = ogArtwork["ArtworkDeviceSubType"] as? Int ?? 0
            mgOgDeviceName = ogArtwork["ArtworkDeviceProductDescription"] as? String ?? ""
            
            let ogRegionCode = ogCacheExtra[MGKey.regionCode] as? String ?? ""
            let ogRegionSysconfig = ogCacheExtra[MGKey.regionSysconfig] as? String ?? ""
            let localeRegion = Locale.current.region?.identifier ?? ""
            if ogRegionCode != "LL" || ogRegionSysconfig != "LL/A" || localeRegion != "US" {
                showRegionTweak = true
            }
            
            guard let parsedBaseline = try PropertyListSerialization.propertyList(from: mgData, options: [], format: nil) as? NSDictionary,
                  let currentDict = try PropertyListSerialization.propertyList(from: mgData, options: [.mutableContainersAndLeaves], format: nil) as? NSMutableDictionary else {
                throw L("无法解析 MobileGestalt 字典数据")
            }
            mgBaselineDict = parsedBaseline
            MGCacheDataCoordinator.shared.recordBaselineIfNeeded(liveDict: currentDict, savedOriginalDict: ogDict)
            if !showRegionTweak,
               case .success((let layout, let curData)) = MGCacheDataCoordinator.shared.resolveValidated(for: currentDict, checkWapiSlot: true) {
                let origFlags = MGCacheDataCoordinator.shared.originalFlags(for: layout, savedOriginalDict: ogDict)
                if origFlags?.greenTea == true || origFlags?.wapi == true || (layout.wapiOffset.map { curData[$0] == 1 } ?? false) {
                    showRegionTweak = true
                }
            }
            switch MGCacheDataCoordinator.shared.resolveValidated(for: currentDict) {
            case .success((let layout, _)):
                let wapiDesc = layout.wapiOffset.map { String(format: "0x%X", $0) } ?? "N/A"
                print(String(format: "[*] (mg-cache) 本机动态解析成功：UUID=%@, 槽位=%d (%d字节), green-tea=0x%X, not-green-tea=0x%X, wapi=%@".loc,
                             layout.uuid, layout.slotCount, layout.byteCount, layout.greenTeaOffset, layout.notGreenTeaOffset, wapiDesc))
            case .failure(let err):
                print(L("[!] (mg-cache) 本机动态解析未通过，已锁定二进制缓存修改：\(err.localizedDescription)"))
            }
            
            if let cacheExtra = currentDict["CacheExtra"] as? NSDictionary,
               let artwork = cacheExtra[MGKey.artwork] as? NSDictionary {
                mgSubtype = artwork["ArtworkDeviceSubType"] as? Int ?? 0
                mgDeviceName = artwork["ArtworkDeviceProductDescription"] as? String ?? ""
                mgEnableDeviceName = (!mgDeviceName.isEmpty && mgDeviceName != mgOgDeviceName)
                mgProductType = cacheExtra[MGKey.prodType] as? String ?? currentOriginalMachineName()
                
                // Detect OS upgrade build mismatch between OriginalGestalt.plist and live MobileGestalt
                let ogBuild = ogDict["CacheVersion"] as? String ?? ""
                let curBuild = currentDict["CacheVersion"] as? String ?? ""
                if !hasPromptedBuildMismatch && !ogBuild.isEmpty && !curBuild.isEmpty && ogBuild != curBuild {
                    hasPromptedBuildMismatch = true
                    if isCurrentGestaltUnmodifiedComparedToOriginal(currentDict: currentDict, ogDict: ogDict) {
                        Alertinator.shared.alert(
                            title: L("检测到系统版本已更新"),
                            body: L("原始备份文件来自旧版系统 (\(ogBuild))，而当前系统已更新至 \(curBuild)（当前缓存处于原厂未修改状态）。\n\n建议立即将原始备份同步更新为 \(curBuild) 的原厂文件，以免后续误用旧版备份覆盖。"),
                            actionLabel: L("更新原始备份"),
                            action: {
                                try? mgSaveOriginalBackupWithDigest(mgData)
                                store.mgCurrentDict = mgLoadData()
                            }
                        )
                    } else {
                        print("(mg) notice: savedGestalt CacheVersion (\(ogBuild)) differs from current (\(curBuild))")
                    }
                }
            }
            
            return currentDict
        } catch {
            print("(mg) failed to get mobilegestalt: \(error.localizedDescription)")
            Haptic.shared.play(.heavy)
            Alertinator.shared.alert(title: L("读取 MobileGestalt 失败！"), body: L("当前无法正常加载配置文件，请返回上一页并检查日志。"), showCancel: false, actionLabel: L("返回"), action: { dismiss() })
        }
        
        return [:]
    }
    
    private func buildCandidateDict() throws -> NSMutableDictionary {
        let snapshotData = try PropertyListSerialization.data(fromPropertyList: store.mgCurrentDict, format: .binary, options: 0)
        guard let candidate = try PropertyListSerialization.propertyList(from: snapshotData, options: [.mutableContainersAndLeaves], format: nil) as? NSMutableDictionary,
              let cacheExtra = candidate["CacheExtra"] as? NSMutableDictionary else {
            throw L("无法构建待写入的 CacheExtra 字典！")
        }
        guard let artwork = cacheExtra[MGKey.artwork] as? NSMutableDictionary else {
            throw L("检测到 ArtworkTraits (\(MGKey.artwork)) 字段缺失或非有效字典结构，为防止丢失屏幕特征已拦截写入！")
        }
        
        let targetSubtype = mgOverrideGates ? mgSubtype : mgOgSubtype
        if targetSubtype > 0 {
            artwork["ArtworkDeviceSubType"] = targetSubtype
        }
        let trimmedName = mgDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if mgEnableDeviceName {
            guard !trimmedName.isEmpty else {
                throw L("开启“自定义机型名称”时名称不能为空！")
            }
            artwork["ArtworkDeviceProductDescription"] = trimmedName
            cacheExtra[MGKey.modelNameOuter1] = trimmedName
            cacheExtra[MGKey.modelNameOuter2] = trimmedName
        } else {
            if !mgOgDeviceName.isEmpty {
                artwork["ArtworkDeviceProductDescription"] = mgOgDeviceName
            }
            for outerKey in [MGKey.modelNameOuter1, MGKey.modelNameOuter2] {
                if let ogVal = store.originalCacheExtraValue(forKey: outerKey) {
                    cacheExtra[outerKey] = ogVal
                } else {
                    cacheExtra.removeObject(forKey: outerKey)
                }
            }
        }
        
        let safeProdType = (!isAppleIntellHD() || mgOverrideGates) ? mgProductType : currentOriginalMachineName()
        if !safeProdType.isEmpty {
            cacheExtra[MGKey.prodType] = safeProdType
        }
        for item in customKeys {
            if let blockedReason = mgIsDangerousCacheExtraKey(item.key) {
                if item.isOn {
                    throw L("自定义键 \(item.key) 已被防白苹果护栏拦截：\(blockedReason)")
                }
                continue
            }
            if item.isOn {
                cacheExtra[item.key] = item.plistValue
            } else if let ogVal = store.originalCacheExtraValue(forKey: item.key) {
                cacheExtra[item.key] = ogVal
            } else {
                cacheExtra.removeObject(forKey: item.key)
            }
        }

        // Self-healing sanitizer: strip non-cached iOS 27 keys and binary CacheData slot keys from CacheExtra
        // in case the device was previously polluted by an older third-party tool before installing Erosion-CN.
        if raveSupported() {
            cacheExtra.removeObject(forKey: MGKey.regionInfo)
            cacheExtra.removeObject(forKey: "0L5PkT61qoH1b/B1USWqjQ")
        }
        for conflictKey in ["iyfxmLogGVIaH7aEgqwcIA", "4snMZS8LJkSctKypt2m+xA", "hiHut/WR+B9Lx/vd0WyeNg", "green-tea", "not-green-tea", "wapi"] + MGKey.advAppIntellKeys + MGKey.mediaHealthAllKeys + MGKey.experimentalCacheSlotKeys {
            cacheExtra.removeObject(forKey: conflictKey)
        }
        return candidate
    }
    
    private func prepareApplyPreview(isFromSheet: Bool = false) {
        do {
            let candidate = try buildCandidateDict()
            if case .failure(let cacheErr) = MGCacheDataCoordinator.shared.validateTransition(from: mgBaselineDict, to: candidate) {
                throw cacheErr.localizedDescription
            }
            let diffs = mgComputeDiff(from: mgBaselineDict, to: candidate)
            if diffs.isEmpty {
                Alertinator.shared.alert(title: L("没有待应用的更改"), body: L("当前各项配置与系统缓存文件中的内容完全一致，无需重复写入。"), showCancel: true)
                return
            }
            let payload = MGDiffPreviewPayload(diffs: diffs, candidate: candidate)
            if diffPreviewPayload != nil {
                diffPreviewPayload = nil
            }
            Alertinator.shared.runWhenPresentationIdle {
                diffPreviewPayload = payload
            }
        } catch {
            Alertinator.shared.alert(title: L("无法生成变更预览"), body: "\(error.localizedDescription)")
        }
    }

    private func mgCommit(_ mgDictToApply: NSMutableDictionary) {
        do {
            let cacheDataChanged = (mgBaselineDict["CacheData"] as? Data) != (mgDictToApply["CacheData"] as? Data)
            let data = try PropertyListSerialization.data(fromPropertyList: mgDictToApply, format: .binary, options: 0)
            let res = mgWriteDetailed(data)
            
            if res.0 {
                print("[*] successfully overwrote and verified mobilegestalt!")
                Haptic.shared.play(.soft)
                store.mgCurrentDict = mgLoadData()
                if autoRespring && !cacheDataChanged {
                    mgr.shouldRespring = true
                } else {
                    let needsRebootHint = store.isEnabled([MGKey.appIntell]) || store.mgRegionRestrictionsBinding().wrappedValue
                    var extraHint = ""
                    if cacheDataChanged {
                        extraHint = L("\n\n⚠️ 本次修改了底层二进制缓存（国行底层限制 / Wi-Fi 显示 / 影像与健康硬件槽位），仅注销无法完全刷新系统守护进程，请务必【手动重启一次手机】使其生效！")
                    } else if needsRebootHint {
                        extraHint = L("\n\n若修改了地区限制或 Apple 智能，注销后建议手动重启一次设备以使 eligibilityd 完全刷新。")
                    }
                    Alertinator.shared.alert(
                        title: L("写入并读回校验成功！"),
                        body: AppMsg.applied + extraHint,
                        actionLabel: L("立即注销"),
                        action: { mgr.shouldRespring = true }
                    )
                }
            } else {
                throw res.1
            }
        } catch {
            print("(mg) failed to apply mobilegestalt: \(error.localizedDescription)")
            Alertinator.shared.alert(title: L("应用 MobileGestalt 失败！"), body: "\(error.localizedDescription)")
        }
    }
    
    private func promptFactoryRestore() {
        Alertinator.shared.alert(
            title: L("确认一键恢复本机原厂参数？"),
            body: MGMsg.revertConfirm,
            actionLabel: L("确认恢复原厂"),
            action: {
                mgRevert()
            }
        )
    }

    private func promptHardwareIdentityRestore() {
        Alertinator.shared.alert(
            title: Bi("确认仅恢复硬件身份？", "Restore Hardware Identity?"),
            body: Bi(
                "将仅从已验证的原厂备份中还原机型标识符 (ProductType)、主板型号 (HWModelStr)、CPU 架构与对应监管型号，同时完整保留当前已开启的 Apple 智能与地区解锁设置。\n\n适用于曾使用机型伪装导致面容 ID (Face ID) 或键盘听写失效的设备。",
                "Restores only ProductType, board model, CPU, and matching regulatory model number from the verified factory backup while keeping your AI and region settings. Restart afterward and test Face ID and dictation."
            ),
            actionLabel: Bi("恢复硬件身份", "Restore Hardware Identity"),
            action: {
                switch mgExecuteHardwareIdentityRestore() {
                case .success(let msg):
                    mgProductType = machineName()
                    mgBaselineDict = (store.mgCurrentDict.copy() as? NSDictionary) ?? [:]
                    Haptic.shared.play(.soft)
                    Alertinator.shared.alert(
                        title: Bi("硬件身份已恢复", "Hardware Identity Restored"),
                        body: msg,
                        actionLabel: L("立即注销"),
                        action: { mgr.shouldRespring = true }
                    )
                case .failure(let err):
                    Alertinator.shared.alert(
                        title: Bi("恢复硬件身份失败", "Hardware Restore Failed"),
                        body: err.localizedDescription
                    )
                }
            }
        )
    }

    private func mgRevert() {
        switch mgExecuteFactoryRestore(alsoResetConfigAndKeypad: false) {
        case .restoredSuccessfully(let details):
            print("[*] successfully reverted and verified mobilegestalt!")
            Haptic.shared.play(.soft)
            mgEnableDeviceName = false
            store.mgCurrentDict = mgLoadData()
            Alertinator.shared.alert(
                title: L("已恢复并校验原厂参数！"),
                body: details,
                actionLabel: L("立即注销"),
                action: { mgr.shouldRespring = true }
            )
        case .blockedNeedsCleanRebuild(let title, let reason):
            Alertinator.shared.alert(
                title: title,
                body: reason,
                actionLabel: L("重建系统纯净原厂缓存"),
                action: {
                    switch mgExecuteCleanCacheRebuild(alsoResetConfigAndKeypad: false) {
                    case .success:
                        Alertinator.shared.alert(
                            title: L("已准备原厂缓存重建！"),
                            body: MGMsg.mgResetComp,
                            showCancel: false,
                            actionLabel: L("退出并手动重启"),
                            action: { exitinator() }
                        )
                    case .failure(let err):
                        Alertinator.shared.alert(title: L("重建缓存失败！"), body: err.localizedDescription)
                    }
                }
            )
        case .failed(let reason):
            print("(mg) failed to revert mobilegestalt: \(reason)")
            Alertinator.shared.alert(title: L("还原 MobileGestalt 失败！"), body: reason)
        }
    }
}

#Preview {
    ContentView()
}
