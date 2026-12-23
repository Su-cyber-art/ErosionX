// SPDX-License-Identifier: GPL-3.0-only
//
//  GestaltSubPages.swift
//  ErosionX
//
//  Secondary native sub-pages for MobileGestalt:
//  1. Experimental Hardware Slots (14 binary CacheData slot rules grouped by domain)
//  2. Model Identity & Display Spoofing (device name, ProductType, ArtworkDeviceSubType, iPadOS)
//  3. System Settings Panels, Internal Debug & Custom Keys
//

import SwiftUI

// MARK: - 1. Experimental Hardware Slots

struct MGExperimentalSlotsView: View {
    @ObservedObject var store: GestaltStore
    @AppStorage("mgOverrideGates") private var mgOverrideGates = false
    let canApply: Bool
    let onApply: () -> Void

    static let trackedRuleGroups: [[MGSlotRule]] = [
        [
            MGSlotRule(key: MGKey.shutterRelaxation, targetValue: true, required: true),
            MGSlotRule(key: MGKey.shutterKeyboardMutePreserve, targetValue: false, required: false),
            MGSlotRule(key: MGKey.shutterLegacyMutePreserve, targetValue: false, required: false)
        ],
        [MGSlotRule(key: MGKey.concurrentHPLPMics, targetValue: true)],
        [
            MGSlotRule(key: MGKey.photosLocalLight, targetValue: true, required: true),
            MGSlotRule(key: MGKey.toneMapping, targetValue: true, required: false),
            MGSlotRule(key: MGKey.hdrDeferredProcessing, targetValue: true, required: false)
        ],
        [
            MGSlotRule(key: MGKey.spatialOverCapture, targetValue: true, required: true),
            MGSlotRule(key: MGKey.stereoAudioRec, targetValue: true, required: false),
            MGSlotRule(key: MGKey.p3VideoRec, targetValue: true, required: false)
        ],
        [
            MGSlotRule(key: MGKey.camButton, targetValue: true, required: true),
            MGSlotRule(key: MGKey.touchSensitiveCamControl, targetValue: true, required: false),
            MGSlotRule(key: MGKey.hardwareDetents, targetValue: true, required: false),
            MGSlotRule(key: MGKey.cameraHaptics, targetValue: true, required: false)
        ],
        [
            MGSlotRule(key: MGKey.legacyBatteryInfo, targetValue: true, required: true),
            MGSlotRule(key: MGKey.legacyDynamicEndOfCharge, targetValue: true, required: false)
        ],
        [
            MGSlotRule(key: MGKey.highLuminanceAOD, targetValue: true, required: true),
            MGSlotRule(key: MGKey.aodFlipbook, targetValue: true, required: false)
        ],
        [MGSlotRule(key: MGKey.carPlay2, targetValue: true)],
        [MGSlotRule(key: MGKey.touchDelivery120Hz, targetValue: true)],
        [
            MGSlotRule(key: MGKey.hearingAidEQ, targetValue: true, required: true),
            MGSlotRule(key: MGKey.hearingAidLE, targetValue: true, required: false),
            MGSlotRule(key: MGKey.hearingAidPowerRed, targetValue: true, required: false)
        ],
        [MGSlotRule(key: MGKey.breathingDisturbances, targetValue: true)],
        [MGSlotRule(key: MGKey.usBloodOxygen, targetValue: false)],
        [
            MGSlotRule(key: MGKey.workoutUltra, targetValue: true, required: true),
            MGSlotRule(key: MGKey.timeInDaylight, targetValue: true, required: false)
        ]
    ]

    static func customEnabledCount(in store: GestaltStore) -> Int {
        var count = 0
        for rules in trackedRuleGroups {
            if !store.isSlotRulesNativeSatisfied(rules) && store.mgSlotRulesBinding(rules).wrappedValue {
                count += 1
            }
        }
        return count
    }

    var body: some View {
        List {
            Section(Bi("影像与音频录制", "Camera & Audio Capture")) {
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
            }

            Section(Bi("显示、触控与车载", "Display, Touch & CarPlay")) {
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
                    title: Bi("120Hz 触控采样上报", "120Hz Touch Sampling"),
                    subtitle: Bi("不改变 60Hz 屏幕显示刷新率", "Does not change 60Hz display refresh rate"),
                    infoTitle: L("120Hz 触控采样投递（测试特性）"),
                    infoMessage: MGMsg.expTouch120Info,
                    rules: [MGSlotRule(key: MGKey.touchDelivery120Hz, targetValue: true)]
                )

                experimentalSlotRuleRow(
                    title: Bi("CarPlay Ultra 车载界面", "CarPlay Ultra"),
                    subtitle: "",
                    infoTitle: L("CarPlay Ultra（测试特性）"),
                    infoMessage: MGMsg.expCarPlay2Info,
                    rules: [MGSlotRule(key: MGKey.carPlay2, targetValue: true)]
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
            }

            Section {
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
                Text(Bi("穿戴与健康监测", "AirPods & Health"))
            } footer: {
                Text(Bi("以上二进制缓存槽位效果因硬件与固件版本而异，修改并点击右上角「应用」后需手动重启手机生效。", "Binary cache slot behavior varies by hardware and iOS version. Tap Apply in the top-right corner and restart your device."))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("实验性硬件槽位", "Experimental Slots"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("应用"), role: .adaptiveConfirm) {
                    onApply()
                }
                .disabled(!canApply)
            }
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
}

// MARK: - 2. Model Identity & Display Spoofing

struct MGIdentityAndDisplayView: View {
    @ObservedObject var store: GestaltStore
    @Binding var mgSubtype: Int
    let mgOgSubtype: Int
    @Binding var mgEnableDeviceName: Bool
    @Binding var mgDeviceName: String
    @Binding var mgProductType: String
    let ogMachineName: String
    @AppStorage("mgOverrideGates") private var mgOverrideGates = false
    let canApply: Bool
    let onApply: () -> Void
    let onRestoreHardwareIdentity: () -> Void

    private var isHardwareSpoofed: Bool {
        (!ogMachineName.isEmpty && mgProductType != ogMachineName)
            || ((store.cacheExtra[MGKey.prodType] as? String) != nil && (store.cacheExtra[MGKey.prodType] as? String) != machineName())
    }

    var body: some View {
        List {
            Section {
                Toggle("自定义机型名称", isOn: $mgEnableDeviceName)
                if mgEnableDeviceName {
                    TextField("输入自定义机型名称", text: $mgDeviceName)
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
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if isHardwareSpoofed {
                    Button {
                        onRestoreHardwareIdentity()
                    } label: {
                        Label(
                            Bi("仅恢复本机硬件身份（修复 Face ID / 听写）", "Restore Hardware Identity Only (Fix Face ID)"),
                            systemImage: "faceid"
                        )
                        .foregroundStyle(.orange)
                    }
                }
            } header: {
                Text(Bi("机型名称与硬件身份", "Device Name & Hardware Identity"))
            } footer: {
                Text(Bi(
                    "旧机型如需体验新版 Siri 界面，建议优先在上一页开启「Siri AI 模式（免伪装机型）」，避免修改 ProductType 导致面容 ID 失效。",
                    "Prefer 'Siri AI Mode (No Hardware Spoof)' on the main MobileGestalt page so Face ID and dictation remain intact."
                ))
            }

            Section {
                PlainToggle(
                    L("显示被隐藏的修改项"),
                    infoType: .warning,
                    infoMessage: MGMsg.hidTweakWarn,
                    isOn: $mgOverrideGates
                )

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
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text(Bi("屏幕子类型与隐藏门槛", "Screen Subtype & Hidden Gates"))
            }

            if machineName().contains("iPad") || mgOverrideGates {
                Section(L("iPadOS 多任务特性")) {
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
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("机型身份与屏幕子类型", "Model & Display Spoofing"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("应用"), role: .adaptiveConfirm) {
                    onApply()
                }
                .disabled(!canApply)
            }
        }
    }
}

// MARK: - 3. System Settings Panels, Internal Debug & Custom Keys

struct MGPanelsAndDebugView: View {
    @ObservedObject var store: GestaltStore
    let ogMachineName: String
    @AppStorage("mgOverrideGates") private var mgOverrideGates = false
    @AppStorage("showCustomKeys") private var showCustomKeys = false
    @AppStorage("mgCustKeyArray") private var customKeys: [MGCustomKey] = []
    let canApply: Bool
    let onApply: () -> Void

    var body: some View {
        List {
            Section(L("系统设置偏好面板")) {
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
            }

            Section {
                PlainToggle(L("启用安全研究设备界面 (SRD UI)"), minVrs: 26.0, isOn: store.mgKeyBinding([MGKey.srd]))

                let internalGateLocked = store.isEnabled([MGKey.appIntell]) || (isAppleIntellHD() && !mgOverrideGates)
                PlainToggle(L("启用 Apple 内部安装模式"), infoType: .info, infoMessage: MGMsg.intInstall, isOn: store.mgKeyBinding([MGKey.intInstall]))
                    .disabled(internalGateLocked && !store.isKeyEnabled(MGKey.intInstall))
                PlainToggle(L("启用内部版本标识 (Internal Build)"), infoType: .info, infoMessage: MGMsg.intBuild, isOn: store.mgKeyBinding([MGKey.intBuild]))
                    .disabled(internalGateLocked && !store.isKeyEnabled(MGKey.intBuild))
            } header: {
                Text(Bi("安全研究与内部调试", "Security Research & Internal Debug"))
            } footer: {
                if isAppleIntellHD() && !mgOverrideGates {
                    Text(Bi("内部构建标识与 Apple 智能冲突，已自动锁定。", "Locked: Internal Build flags conflict with Apple Intelligence."))
                }
            }

            Section {
                Toggle("启用自定义键值功能", isOn: $showCustomKeys)
                if showCustomKeys {
                    NavigationLink(destination: CustomKeyView()) {
                        HStack {
                            Label(Bi("管理自定义混淆键值", "Manage Custom Obfuscated Keys"), systemImage: "pencil")
                            Spacer()
                            let activeCount = customKeys.filter(\.isOn).count
                            if activeCount > 0 {
                                Text(Bi("\(activeCount) 项启用", "\(activeCount) active"))
                                    .font(.caption)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            } header: {
                Text(Bi("自定义混淆键值", "Custom Keys"))
            } footer: {
                Text(Bi("所有自定义 CacheExtra 键值均受防白苹果护栏校验保护。", "Custom CacheExtra keys are checked against bootloop-safety guardrails before writing."))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("设置面板与内部调试", "Panels & Debug"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("应用"), role: .adaptiveConfirm) {
                    onApply()
                }
                .disabled(!canApply)
            }
        }
    }
}
