//
//  GestaltStore.swift
//  Erosion
//
//  Created by lunginspector on 8/19/26.
//

import SwiftUI

import Combine

enum MGURL {
    static let fsGestaltURL = URL(fileURLWithPath: "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist")
    static let savedGestaltURL = URL.documentsDirectory.appendingPathComponent("OriginalGestalt.plist")
    static let savedGestaltSHA256URL = URL.documentsDirectory.appendingPathComponent("OriginalGestalt.sha256")
    static let preApplyGestaltURL = URL.documentsDirectory.appendingPathComponent("PreApplyGestalt.plist")
    // System-level vault inside mobilegestaltcache Caches: survives sideload app uninstall/reinstall while excluded from iCloud/Finder migration
    static let systemVaultGestaltURL = URL(fileURLWithPath: "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/.erosion_factory_vault.plist")
    static let systemVaultSHA256URL = URL(fileURLWithPath: "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/.erosion_factory_vault.sha256")
}

enum MGRegionUnlockMode: String, CaseIterable, Identifiable {
    case fullUS = "full_us"
    case regionCodeOnly = "ll_only"

    static let defaultsKey = "mgRegionUnlockMode"
    var id: String { rawValue }
}

enum MGMsg {
    // warnings
    static var region: String {
        LocalizationManager.isEnglish
            ? "Defaults to Full US (LL + LL/A) with a matching US regulatory model (Axxxx). You can switch to \"Region Code LL Only\" below to keep CH/A dual-SIM compatibility. Use at your own risk."
            : "开启后默认改为完整美版 (LL + LL/A) 并填入对应美版监管型号；如需保留国行双实体卡槽与 eSIM 兼容，可在下方切为「仅改区域代码 LL」。请遵守当地法规并自行承担风险。"
    }
    static var regionModeInfo: String {
        LocalizationManager.isEnglish
            ? "1. Full US (LL + LL/A, Default):\nSets RegionCode to LL, RegionInfo/Sysconfig to LL/A, and maps the matching US regulatory model (Axxxx) for maximum cross-region feature consistency.\n\n2. Region Code LL Only (Keeps CH/A & Dual-SIM):\nChanges only RegionCode to LL while keeping your factory CH/A suffix and regulatory model — unlocks baseline Apple Intelligence without triggering eSIM-only US baseband conflicts on dual-SIM models."
            : "1. 完整美版 LL + LL/A（默认）：\n同步修改区域代码 (LL)、销售地区 (LL/A) 与对应美版监管型号 (Axxxx)，跨区特性兼容性最完整。\n\n2. 仅改区域代码 LL（保留 CH/A 与双卡兼容）：\n只把区域代码改为 LL，保留原机 CH/A 后缀与原厂监管型号。既满足基础 Apple 智能准入，也能避免国行双实体卡 + eSIM 机型（如 18 Pro 系列）因映射无卡槽美版型号引发卡槽冲突。"
    }
    static var ipadOS: String { L("如果你当前设置了字母数字混合锁屏密码，请切勿开启此项！开启后也切勿关闭“在台前调度中显示程序坞”，否则会导致设备软砖（白苹果循环）。启用 iPadOS 界面后可能出现界面错位、部分应用不兼容等问题。") }
    static var support: String {
        LocalizationManager.isEnglish
            ? "Back up important data first. Some features depend on physical hardware or Apple server policies and may not work on every device. All modifications are at your own risk."
            : "修改前请备份重要数据。部分功能同时受物理硬件与苹果服务端策略限制，未必在所有机型生效，修改风险需自行承担。"
    }
    static var mgReset: String {
        LocalizationManager.isEnglish
            ? "Deletes the current MobileGestalt cache file so iOS regenerates a clean factory cache from hardware fuses on your next reboot."
            : "删除当前 MobileGestalt 缓存文件，重启后系统会直接从主板硬件重新生成纯净原厂配置，适合彻底清除历史残留。"
    }
    
    // info
    static var chargeLimitInfo: String {
        LocalizationManager.isEnglish
            ? "The 80% Charge Limit requires PMU hardware registers introduced with the iPhone 15 series.\n\n⚠️ On iPhone 14 or older (and legacy iPads), enabling this only exposes the UI toggle while causing Settings → Battery → Battery Health to hang on an infinite loading spinner. Auto-locked on unsupported hardware; if previously enabled, turn this off, tap Apply, and cold reboot to restore Battery Health."
            : "「80% 充电上限」依赖 iPhone 15 系列起才有的电源管理芯片（PMU）硬件接口。\n\n⚠️ 在 iPhone 14 系列及更早机型或旧款 iPad 上强开，虽会显示开关，但进入「设置 → 电池 → 电池健康」会因读不到硬件状态而一直转圈。旧机型已默认防呆锁定；如此前开启过，关闭本项并应用冷重启即可恢复。"
    }
    static var liquidGlass: String {
        LocalizationManager.isEnglish
            ? "Switches iOS 26/27 Liquid Glass to its lower-overhead rendering path to reduce GPU load, heat, and battery drain (respring or reboot to apply)."
            : "改用 iOS 26/27 液态玻璃低开销渲染模式，减少 GPU 占用、发热与耗电（注销或重启生效）。"
    }
    static var chinaCacheUnlock: String {
        LocalizationManager.isEnglish
            ? "Clears the Mainland China green-tea restriction flag in CacheData (validated against your live libMobileGestalt.dylib):\n\n• Unlocks FaceTime Audio and baseline Apple Intelligence eligibility on CH/A devices;\n• Removes regional geo-fencing for overseas eSIM provisioning on CH/A models equipped with physical eUICC hardware (e.g. iPhone Air, iPhone 18 series).\n\nNote: On iOS 26/27, clearing green-tea also switches per-app network permissions to the international Cellular-only toggle (hiding per-app Wi-Fi off). Turn off and reboot anytime to restore."
            : "修改 CacheData 中的 green-tea 国行底层标记（写入前自动校验本机系统库偏移与完整性）：\n\n• 解锁国行 FaceTime 音频与 Apple 智能底层准入；\n• 在内置物理 eSIM 芯片的国行机型（如 iPhone Air、iPhone 18 系列）上解除境外 eSIM 写卡限制（无 eSIM 芯片的纯双实体卡机型无法凭软件写虚拟卡）。\n\n注：iOS 26/27 下开启本项会同步切换为国际版“蜂窝数据”开关逻辑，隐藏单应用“不允许联网”选项；关闭并冷重启即可恢复。"
    }
    static var wapiToWifi: String {
        LocalizationManager.isEnglish
            ? "Replaces \"WLAN\" with \"Wi-Fi\" across Settings and Control Center.\n\n⚠️ Note: International Wi-Fi mode hides the WAPI toggle and removes China-specific per-app Wi-Fi blocking (\"Off / WLAN / WLAN & Cellular\"). Keep this off if you need per-app network blocking."
            : "将系统“设置”与控制中心的“无线局域网”改为国际版“Wi-Fi”。\n\n⚠️ 开启后会隐藏 WAPI 开关，并失去国行特有的单应用“不允许联网”控制（仅能关闭蜂窝数据，无法禁止单个应用连 Wi-Fi）。如需单应用断网请保持关闭。"
    }
    static var intInstall: String {
        LocalizationManager.isEnglish
            ? "Exposes leftover Apple internal debug settings. May break reinstalling stock Apple apps from the App Store and conflicts with Apple Intelligence."
            : "开启正式版系统内残留的 Apple 内部调试项。可能导致自带应用无法从 App Store 重装，且与 Apple 智能互斥。"
    }
    static var intBuild: String {
        LocalizationManager.isEnglish
            ? "Displays internal storage diagnostics in Settings. May cause compatibility glitches on some devices (especially iPadOS)."
            : "在“设置”中显示内部存储调试信息，在部分设备（尤其是 iPadOS）上可能引起兼容问题。"
    }
    static var appleIntellInfo: String {
        LocalizationManager.isEnglish
            ? "Enables the Apple Intelligence master flag on older unsupported models and bundles:\n• Photos Clean Up\n• Notes Handwriting Synthesis\n\nNote: Actually downloading on-device models on unsupported chips usually also requires Model Spoofing and Lifting Regional Restrictions (cold reboot to apply)."
            : "为旧机型开启 Apple 智能总开关，并同步打开「相册消除」与「备忘录手写体合成」。\n\n注：旧机型如需拉取端侧模型，通常还需配合「机型伪装」与「解除地区限制」（冷重启生效）。"
    }
    static var advAppleIntell: String {
        LocalizationManager.isEnglish
            ? "Hardware verification on iPhone 15 Pro – 18 Pro Max confirms Audio Intelligence (slot #178) is natively false on iPhone/iPad, while Personal Translator (slot #266) is natively true on all AI-capable iPhones.\n\n⚠️ Forcing #178 ON or accidentally setting #266 OFF breaks ModelCatalog validation and causes instant 0-second errors in Photos High-Quality Clean Up and Camera Siri. Keep the stock baseline (#266 = true, #178 = false); tap One-Tap Fix at the top if skewed by an older tool."
            : "真机核验确认：iOS 27「音频智能 (#178)」在 iPhone / iPad 原厂均为关闭，而「个人实时翻译 (#266)」在原生 AI 机型出厂即为开启。\n\n⚠️ 强开 #178 或误关 #266 会导致模型校验直接报错，造成照片「高质量消除、扩图」与「相机 Siri」瞬间失败。护栏已锁定原厂基线；若曾被旧工具改乱，点顶部体检卡「一键配齐 / 修复」并冷重启即可。"
    }
    static var audioMixInfo: String {
        LocalizationManager.isEnglish
            ? "Unlocks Audio Mix in Photos/Camera video editing (Standard, In-Frame, Studio, and Cinematic voice separation). Cold reboot to apply."
            : "解锁相册与相机视频编辑中的“混音 (Audio Mix)”，支持标准、语音突显、录音棚、电影效果四档人声分离（冷重启生效）。"
    }
    static var spatialAudioInfo: String {
        LocalizationManager.isEnglish
            ? "Unlocks 3D Spatial Audio capture in Camera video recording and spatial soundstage rendering in FaceTime (cold reboot to apply)."
            : "开启相机视频 3D 空间音频拾音与 FaceTime 空间声场效果（冷重启生效）。"
    }
    static var spatialFaceTimeInfo: String {
        LocalizationManager.isEnglish
            ? "Enables 3D Spatial Audio rendering during FaceTime calls. Pure software rendering — safe on iPhone 15 Pro and older without affecting Voice Memos (cold reboot to apply)."
            : "开启 FaceTime 通话 3D 空间音频效果（纯软件渲染，兼容旧机型且不影响语音备忘录录音，冷重启生效）。"
    }
    static var spatialAudioRecInfo: String {
        LocalizationManager.isEnglish
            ? "Controls Camera 3D Spatial Audio capture and Voice Memos \"Studio\" 4-channel mode.\n\n⚠️ Requires the 4-mic array on iPhone 16 series and newer (already natively enabled there). On 3-mic devices (iPhone 15 Pro and older), enabling it adds a non-functional \"Studio\" option in Voice Memos that aborts recording immediately, so unsupported devices are auto-locked."
            : "控制相机 3D 空间音频拾音与语音备忘录“录音室”四声道模式。\n\n⚠️ 物理依赖 iPhone 16 系列起的四麦克风阵列（支持机型出厂已开）。三麦克风旧机型强开会导致语音备忘录选“录音室”点录音即中断，已默认防呆锁定。"
    }
    static var responsiveShutterInfo: String {
        LocalizationManager.isEnglish
            ? "Reduces shutter-to-capture pipeline latency in Camera for instant zero-lag shots on tap (cold reboot to apply)."
            : "缩短相机按下快门到成像的触发延迟，提升抓拍响应速度（冷重启生效）。"
    }
    static var hypertensionInfo: String {
        LocalizationManager.isEnglish
            ? "Enables Hypertension Notifications, trend analysis, and logging guides in the Health app (cold reboot to apply)."
            : "开启“健康”App 中的高血压趋势评估、风险通知与记录向导（冷重启生效）。"
    }
    static var callScreeningGuide: String {
        LocalizationManager.isEnglish
            ? "Mandarin Call Screening + Apple Intelligence Coexistence Setup:\n\n1. MobileGestalt: Enable Lift Regional Restrictions (LL / LL/A);\n2. Settings → General → Language & Region: Set Region to Taiwan and keep Simplified Chinese first;\n3. Settings → Apple Intelligence & Siri: Set Siri Language to Chinese (Mandarin - Mainland China);\n4. Proxy Routing: Keep guzzoni.apple.com & *.siri.apple.com on DIRECT (with always-real-ip), and route api-siri-prod.apple.com, gspe1-ssl.ls.apple.com, apple-relay.*, issuer.apple.com, and OpenAI to a UDP-capable US proxy (see AppleFlow)."
            : "【普通话来电询问 + Apple 智能共存四步配置】\n\n1. MobileGestalt：开启本页“解除地区限制 (LL / LL/A)”；\n2. 设置 → 通用 → 语言与地区：地区设为【台湾】，首选语言第一项保持【简体中文】；\n3. 设置 → Apple 智能与 Siri：Siri 语言设为【中文（普通话 - 中国大陆）】；\n4. 分流规则：guzzoni.apple.com 与 *.siri.apple.com 保持【直连 + 真实 IP】，将 api-siri-prod.apple.com、gspe1-ssl.ls.apple.com、apple-relay.*、issuer.apple.com 与 OpenAI 分流至支持 UDP 的美国节点。"
    }
    static var expNotice: String {
        LocalizationManager.isEnglish
            ? "Experimental binary CacheData hardware slots verified against your device's libMobileGestalt.dylib. Actual behavior depends on physical sensors and eligibilityd regional policies; cold reboot after applying, and turn off or restore backup anytime."
            : "本组实验开关直接修改经本机系统库校验的 CacheData 硬件槽位。实际效果受物理传感器和系统策略影响，没有对应硬件时可能仅显示菜单入口；修改后请冷重启验证，随时可关闭还原。"
    }
    static var expShutterMuteInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Modifies 3 CacheData camera shutter relaxation slots to allow muting the shutter on JP/KR models. Note: If an active JP/KR SIM card is registered on a domestic JP/KR carrier, countryd may still enforce the shutter sound dynamically."
            : "【测试特性】组合修改 3 个相机快门音豁免槽位，尝试解除日版 (J/A)、韩版 (KH/A) 强制快门音（注：若插着日韩当地 SIM 卡并驻留日韩基站，系统仍可能按运营商国家码动态强制出声）。"
    }
    static var expStudioMicsInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables concurrent high/low-power dual-mic capture (DeviceSupportsConcurrentHPLPMics) for Voice Memos layered recording (requires DSP hardware, reboot to apply)."
            : "【测试特性】开启双阵列麦克风并发拾音槽位，用于语音备忘录伴奏叠录与人声分离（需硬件 DSP 支持，重启生效）。"
    }
    static var expPhotoToneInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables PhotosLocalLight, ToneMapping, and HDRDeferredProcessing slots for enhanced local lighting and HDR photo rendering (reboot to apply)."
            : "【测试特性】开启相册局部光影重绘、新一代色调映射与深度 HDR 延迟处理槽位（重启生效）。"
    }
    static var expSpatialStereoInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables SpatialOverCapture, StereoAudioRecording, and P3ColorspaceVideoRecording video capture slots (reboot to apply)."
            : "【测试特性】开启超取景框空间视角重构、立体声拾音与 P3 广色域视频录制槽位（重启生效）。"
    }
    static var expCamControlInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Unlocks the full Settings → Camera → Camera Control capacitive slide/light-press panel (UI-only on devices without the physical button, reboot to apply)."
            : "【测试特性】解锁完整的“设置 → 相机 → 相机控制”轻按与滑动变焦设置页（无实体按键机型仅显示面板，重启生效）。"
    }
    static var expLegacyBatteryInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables legacy battery manufacture date, first-use, and cycle-count rows in Settings → Battery / About on older devices (reboot to apply)."
            : "【测试特性】在旧机型的“设置 → 电池 / 关于本机”中尝试显示电池生产日期、初次使用与循环次数（重启生效；也可在“物理电池寿命与温控遥测”直接查看）。"
    }
    static var expHighLumAODInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables outdoor high-luminance Always-On Display and Flipbook low-power frame buffering (non-LTPO screens will use extra standby power, reboot to apply)."
            : "【测试特性】开启户外高亮全天候显示与低功耗帧缓冲渲染（非 LTPO 屏幕开启 AOD 会明显增加待机耗电，重启生效）。"
    }
    static var expCarPlay2Info: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables next-generation multi-cluster CarPlay Ultra protocol support (DeviceSupportsCarPlay2, reboot to apply)."
            : "【测试特性】开启新一代多屏车载仪表 CarPlay Ultra 协议支持（重启生效）。"
    }
    static var expTouch120Info: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables the 120Hz touch-event delivery pipeline (60Hz display panels remain 60fps visually; affects touch delivery only, reboot to apply)."
            : "【测试特性】启用 120Hz 触控采样事件投递（60Hz 屏幕无法突破 60 帧显示刷新率，仅作用于触控采样层，重启生效）。"
    }
    static var expHearingAidInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables 3 hearing-health equalization and clinical hearing-aid slots for AirPods Pro 2 / 3 (still subject to regional medical eligibilityd checks, reboot to apply)."
            : "【测试特性】开启听力均衡与助听器辅助槽位，配合 AirPods Pro 2 / 3 使用（部分地区仍受系统医疗围栏限制，重启生效）。"
    }
    static var expSleepApneaInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Unlocks Health → Respiratory → Breathing Disturbances sleep-apnea risk tracking (requires Apple Watch sleep data, reboot to apply)."
            : "【测试特性】解锁“健康 → 呼吸 → 呼吸紊乱”睡眠呼吸暂停评估页（需配合 Apple Watch 睡眠数据，重启生效）。"
    }
    static var expUSBloodOxygenInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Clears the US patent-ban software block on Blood Oxygen measurements for US (LL/A) devices (CH/A models are already unrestricted, reboot to apply)."
            : "【测试特性】解除美版 (LL/A) 设备因专利限制触发的血氧测量软件屏蔽（国行机型原生未受限，无需开启）。"
    }
    static var expWorkoutUltraInfo: String {
        LocalizationManager.isEnglish
            ? "[Experimental] Enables Workout Ultra Mode and Health Time in Daylight ambient tracking entries (reboot to apply)."
            : "【测试特性】开启极限户外运动辅助模式与健康“日光下时间”统计入口（重启生效）。"
    }
    static var expSiriHubInfo: String {
        LocalizationManager.isEnglish
            ? "DeviceSupportsSiriHub is exclusively for HomeAccessory / HomePad hubs.\n\n⚠️ Enabling it on iPhone/iPad makes assistantd wait forever for non-existent SiriHub assets (\"Adding Siri support...\"). Auto-locked on iPhone/iPad; if enabled earlier, turn off and cold reboot to fix."
            : "SiriHub 属于智能家居中枢硬件专属标记。\n\n⚠️ 在 iPhone / iPad 上开启会导致 Siri 无限卡在“正在添加 Siri 支持内容”无法使用！已默认锁定禁止开启；若旧版曾开过，关闭并冷重启即可恢复。"
    }
    static var spoofUseless: String {
        LocalizationManager.isEnglish
            ? "Model spoofing can break Face ID or Wi-Fi! Your hardware natively supports Apple Intelligence — leave this at Default and only use Lift Regional Restrictions above."
            : "伪装机型可能导致面容 ID 或 Wi-Fi 失效！本机硬件已原生支持 Apple 智能，无需改机型（国行只需开启上方“解除地区限制”）。"
    }
    static var spoofAI: String {
        LocalizationManager.isEnglish
            ? "Spoofing ProductType may break Face ID, Wi-Fi, or offline voice models on incompatible chips. After reverting spoofing, avoid reopening Settings → Apple Intelligence & Siri."
            : "伪装机型可能导致面容 ID、Wi-Fi 或离线语音包异常。恢复默认机型后，请勿再点进“设置 → Apple 智能与 Siri”页面。"
    }
    static var subtype: String {
        LocalizationManager.isEnglish
            ? "Only change Device Subtype to adjust Dynamic Island vertical offset or screen metrics. Pair with \"Enable Dynamic Island\" below on notch devices."
            : "仅在需要调整灵动岛位置或屏幕分辨率特征时修改。非灵动岛机型开启灵动岛请同步打开下方“启用灵动岛”。"
    }
    static var mgResetComp: String {
        LocalizationManager.isEnglish
            ? "Removed current MobileGestalt cache and archived your old backup. Please cold reboot now so iOS regenerates a clean factory cache from hardware."
            : "已移除当前 MobileGestalt 缓存并归档旧备份。请立即【手动关机重启】，系统将从主板硬件重新生成纯净原厂配置。"
    }
    static var revertComp: String {
        LocalizationManager.isEnglish
            ? "Factory MobileGestalt backup restored and verified on disk. Please cold reboot to complete restoration."
            : "已恢复原厂备份并通过落盘校验，请【手动关机重启】使所有参数彻底复原。"
    }
    static var revertConfirm: String {
        LocalizationManager.isEnglish
            ? "Restore factory MobileGestalt parameters:\n\n1. Verify factory backup SHA-256, OS build, CacheUUID, and hardware model;\n2. Write back in-place with F_FULLFSYNC and readback check;\n3. Reset custom keys, device name, and gate overrides."
            : "即将恢复本机原厂 MobileGestalt 参数：\n\n1. 校验原厂备份 SHA-256、系统版本、CacheUUID 与硬件型号；\n2. 原位安全写回并做读回核验；\n3. 同步清空自定义键值与自定义机型名。"
    }
    static var globalFactoryRestoreConfirm: String {
        LocalizationManager.isEnglish
            ? "One-tap full factory parameter restore (your personal apps, photos, and data are untouched):\n\n1. Restore and verify factory MobileGestalt backup;\n2. Clear lock-screen footnote, asset tag, and fake supervision residue (preserving genuine MDM);\n3. Reset custom dialer keypad caches and local tweak states."
            : "即将恢复全模块原厂参数（不会影响照片、聊天记录等任何个人资料）：\n\n1. 校验并恢复 MobileGestalt 原厂备份；\n2. 清除锁屏底部文字、资产铭牌与伪监管残留（不影响真实企业 MDM）；\n3. 清理自定义拨号键盘缓存并复位本地开关。"
    }

    // settings
    static var mgResetSavWarn: String {
        LocalizationManager.isEnglish
            ? "Restore all active tweaks to stock BEFORE regenerating the factory backup — otherwise current edits will be baked into the new backup!"
            : "重新生成原始备份前，请先还原所有已开启的修改，否则当前修改会被录进新备份中！"
    }
    static var hidTweakWarn: String {
        LocalizationManager.isEnglish
            ? "Exposes tweaks that are already native to or incompatible with your hardware. Changing incompatible options may break system features."
            : "开启后将显示本机已原生支持或硬件不兼容的隐藏选项，随意改动可能导致功能异常。"
    }
}

enum MGKey {
    // bindings
    static let ipadosCacheEx = [
        "uKc7FPnEO++lVhHWHFlGbQ", // ipad
        "mG0AnH/Vy1veoqoLRAIgTA", // MedusaFloatingLiveAppCapability
        "UCG5MkVahJxG1YULbbd5Bg", // MedusaOverlayAppCapability
        "ZYqko/XM5zD3XBfN5RmaXA", // MedusaPinnedAppCapability
        "nVh/gwNpy7Jv1NOk00CMrw", // MedusaPIPCapability,
        "qeaj75wk3HF4DwQ8qbIi7g", // DeviceSupportsEnhancedMultitasking
    ]
    
    // hardware features
    static let island = "YlEtTtHlNesRBMal1CqRaA" // DeviceSupportsDynamicIsland
    static let AOTime = "j8/Omm6s1lsmTDFsXjsBfA" // DeviceSupportsAlwaysOnTime
    static let AOD = "2OOJf1VhaM7NxfRok3HbWQ" // DeviceSupportsAlwaysOnDisplay
    static let AODVibrancy = "ykpu7qyhqFweVMKtxNylWA" // DeviceSupportsAODVibrancy
    static let liquidGlassLowPower = "SAGvsp6O6kAQ4fEfDJpC4Q" // Liquid Glass Low-Power Rendering
    static let chargeLim = "37NVydb//GP/GrhuTN+exg" // DeviceSupports80ChargeLimit
    static let bootChime = "QHxt+hGLaBPbQJbXiUJX3w" // DeviceSupportsBootChime
    
    // internal
    static let intInstall = "EqrsVvjcYDdxHBiQmGhAWw" // apple-internal-install
    static let intBuild = "LBJfwOEzExRxzlAnSuI7eg" // InternalBuild
    
    // eligibility
    static let srd = "XYlJKKkj2hztRP1NWWnhlw" // ResearchFuse
    static let appIntell = "A62OafQ85EJAiiqKn4agtg" // DeviceSupportsGenerativeModelSystems
    static let photosCleanUp = "XNCjqOupLM/S8fNyxRNQTA" // Photos Clean Up
    static let handwritingSynth = "YgYIIViDt1kgzyIsIV61vA" // Handwriting Synthesis
    static let appIntellAllKeys = [
        "A62OafQ85EJAiiqKn4agtg", // DeviceSupportsGenerativeModelSystems
        "XNCjqOupLM/S8fNyxRNQTA", // Photos Clean Up
        "YgYIIViDt1kgzyIsIV61vA", // Handwriting Synthesis
    ]
    static let audioIntell = "rb2tKZxlj0Gm2tBmUQSLqQ" // supports-audio-intelligence
    static let personalTranslator = "M1n2sAqf33NAOgZRGxQYBA" // supports-personal-translator
    static let advAppIntellKeys = [
        "rb2tKZxlj0Gm2tBmUQSLqQ", // Audio Intelligence
        "M1n2sAqf33NAOgZRGxQYBA", // Personal Translator
    ]
    static let advAppIntellRules: [MGSlotRule] = [
        MGSlotRule(key: "rb2tKZxlj0Gm2tBmUQSLqQ", targetValue: true, required: false),
        MGSlotRule(key: "M1n2sAqf33NAOgZRGxQYBA", targetValue: true, required: false),
    ]
    static let regionCode = "h63QSdBCiT/z0WU6rdQv6Q" // RegionCode
    static let regionInfo = "zHeENZu+wbg7PUprwNwBWg" // RegionInfo
    static let regionSysconfig = "yK+xavymRGZ3xWc1tb8XDg" // RegionInfoFromSysconfig
    static let regModelNumber = "97JDvERpVwO+GHtthIh7hA" // RegulatoryModelNumber

    // media, camera & health (CacheData boolean slots)
    static let audioMix = "aVL5GE3tx0LSCI/ErfrJGA"            // CameracinematicAudioTrackRendering (Audio Mix)
    static let spatialAudioRec = "X6NGcYcvHmbqlR8hLXASJA"     // spatial-audio-recording
    static let spatialFaceTimeAudio = "/EVOCjM/Nmb2roP5ebtEFA"// spatial-facetime-audio
    static let spatialAudioAllKeys = [
        "X6NGcYcvHmbqlR8hLXASJA",
        "/EVOCjM/Nmb2roP5ebtEFA",
    ]
    static let responsiveShutter = "gQDt76Te0SPw7N8oTLrBFw"   // ResponsiveShutter
    static let hypertensionNotif = "4fh9efw4o1yaFqkXNCXoeA"   // HypertensionNotifications
    static let mediaHealthAllKeys = [
        "aVL5GE3tx0LSCI/ErfrJGA",
        "X6NGcYcvHmbqlR8hLXASJA",
        "/EVOCjM/Nmb2roP5ebtEFA",
        "gQDt76Te0SPw7N8oTLrBFw",
        "4fh9efw4o1yaFqkXNCXoeA",
    ]
    
    // prefs
    static let crashDet = "HCzWusHQwZDea6nNhaKndw" // DeviceSupportsCollisionSOS
    static let pwm = "6IejgN+1Fmu5/QrZFOIeNw" // DeviceSupportsPulseWidthMaximization
    static let appPencil = "yhHcB0iH0d1XzPO/CFd3ow" // DeviceSupportsApplePencil
    static let camButton = "CwvKxM2cEogD3p+HYgaW0Q" // CameraButtonCapability
    static let grapPefr = "oOV1jhJbdV3AddkcCg0AEA" // apple-graphics-performance-tier
    static let actButton = "cT44WE1EohiwRzhsZ8xEsw" // RingerButtonCapability
    static let tapToWake = "yZf3GTRMGTuwSV/lD7Cagw" // DeviceSupportsTapToWake
    
    // ipados
    static let stageMgr = "qeaj75wk3HF4DwQ8qbIi7g" // DeviceSupportsEnhancedMultitasking
    
    // lookup
    static let deviceClass = "+3Uf0Pm5F8Xy7Onyvko0vA" // DeviceClass
    static let artwork = "oPeik/9e8lQWMszEjbPzng" // ArtworkTraits
    static let prodType = "h9jDsbgj7xIVeIQ8S3/X3Q" // ProductType
    static let hwModelStr = "oYicEKzVTz4/CxxE05pEgQ" // HWModelStr (BoardId)
    static let cpuArch = "5pYKlGnYYBzGvAlIU8RjEQ" // CPUArchitecture
    static let siriMode = "a3n5T9sFtlyQ74NEp9ESxg" // SiriMode (2 = Siri AI Mode without spoofing hardware)
    static let hardwareIdentityKeys = [
        "h9jDsbgj7xIVeIQ8S3/X3Q",
        "oYicEKzVTz4/CxxE05pEgQ",
        "5pYKlGnYYBzGvAlIU8RjEQ",
        "97JDvERpVwO+GHtthIh7hA",
    ]
    static let modelNameOuter1 = "Z/dqyWS6OZTRy10UcmUAhw" // DeviceProductDescription
    static let modelNameOuter2 = "bbtR9jQx50Fv5Af/affNtA" // MarketingNameString

    // [测试特性] Experimental CacheData Boolean Slot Keys
    static let shutterRelaxation = "P4ZJVy/zYuLy4ejRKP+0DA"
    static let shutterKeyboardMutePreserve = "bGUN8lS6sYzy3xhePubp8A"
    static let shutterLegacyMutePreserve = "Bim3FC83Te8QX1kfSpqYKQ"
    static let concurrentHPLPMics = "dI30ovtFUIeLioNQKDMbGQ"
    static let photosLocalLight = "m9ORTKMgu9A+zF+A61Zz5A"
    static let toneMapping = "Lcu6Zck+C/+AMO8qULacDw"
    static let hdrDeferredProcessing = "JkZlE8z9YwHjE1hnbMhcgA"
    static let spatialOverCapture = "SjQQ07G8UacM7E69G7dPbg"
    static let stereoAudioRec = "YlK+0xmxNWhNn/+r8SM8kA"
    static let p3VideoRec = "1eBwtCIwbIDdC80wiyzfow"
    static let touchSensitiveCamControl = "lyJZrSDc8J8eQ5Zb7A1Rvw"
    static let hardwareDetents = "V9pLLbPQhyb75bbdTioZVw"
    static let cameraHaptics = "XriAxQ+JY1z5nt5f3ftXVw"
    static let legacyBatteryInfo = "Rq0MF/w+gXM66Ii4fkWOzg"
    static let legacyDynamicEndOfCharge = "nfR1IphTGCaoFNu3NrCtWQ"
    static let highLuminanceAOD = "7brdL5xrEUWnlF9C0kdg5A"
    static let aodFlipbook = "aoJSd/MXk7M40NgXTM6x+g"
    static let carPlay2 = "PR+xeEtTAiUN0R25+EYGfw"
    static let touchDelivery120Hz = "2OK50OGmkXM1ospsh766WQ"
    static let hearingAidEQ = "SMgTCc2v9AU2ziIHRX8qww"
    static let hearingAidLE = "RyXm3yMC4ejlFvwlEI509w"
    static let hearingAidPowerRed = "u3c0R+31Df4SUTHrICQkTg"
    static let breathingDisturbances = "e0HV2blYUDBk/MsMEQACNA"
    static let usBloodOxygen = "E4vGMChwcVRKD8hMVxnRvg"
    static let workoutUltra = "fu+4kyf8VcMBtgbMyJlLtg"
    static let timeInDaylight = "8gVfz9/8R1OtWBBtI0o/+Q"
    static let siriHub = "waGD2UTpntjbDXD1r3oALQ"
    static let onDeviceSiri = "O/7gbXWA5X2IRPVtDRU+bw"
    static let modelPruning = "m4xs4mhvxnAopYrApoLDMw"

    static let experimentalCacheSlotKeys: [String] = [
        shutterRelaxation,
        shutterKeyboardMutePreserve,
        shutterLegacyMutePreserve,
        concurrentHPLPMics,
        photosLocalLight,
        toneMapping,
        hdrDeferredProcessing,
        spatialOverCapture,
        stereoAudioRec,
        p3VideoRec,
        touchSensitiveCamControl,
        hardwareDetents,
        cameraHaptics,
        legacyBatteryInfo,
        legacyDynamicEndOfCharge,
        highLuminanceAOD,
        aodFlipbook,
        carPlay2,
        touchDelivery120Hz,
        hearingAidEQ,
        hearingAidLE,
        hearingAidPowerRed,
        breathingDisturbances,
        usBloodOxygen,
        workoutUltra,
        timeInDaylight,
        siriHub,
        onDeviceSiri,
        modelPruning
    ]
}

struct MGSlotRule: Equatable {
    let key: String
    let targetValue: Bool
    var required: Bool = true
}

final class GestaltStore: ObservableObject {
    static let shared = GestaltStore()
    
    @Published var mgCurrentDict = NSMutableDictionary()
    var cacheExtra: NSMutableDictionary {
        return mgCurrentDict["CacheExtra"] as? NSMutableDictionary ?? NSMutableDictionary()
    }
    
    init() {}
    
    // MARK: helpers
    func originalCacheExtraValue(forKey key: String) -> Any? {
        guard let ogDict = NSDictionary(contentsOf: MGURL.savedGestaltURL),
              let ogCacheExtra = ogDict["CacheExtra"] as? NSDictionary else {
            return nil
        }
        return ogCacheExtra[key]
    }
    
    func restoreOrRemoveKey(_ key: String) {
        if let ogVal = originalCacheExtraValue(forKey: key) {
            self.cacheExtra[key] = ogVal
        } else {
            self.cacheExtra.removeObject(forKey: key)
        }
    }

    func disableBooleanExtraKey(_ key: String, enableValue: Int = 1) {
        if let ogVal = originalCacheExtraValue(forKey: key) {
            // If OriginalGestalt.plist was captured on an already-polluted system (e.g. another tool injected `1`),
            // strip the polluted key instead of restoring `1` so the user can turn the switch off directly.
            if let ogNum = ogVal as? NSNumber, ogNum.intValue == enableValue {
                self.cacheExtra.removeObject(forKey: key)
            } else {
                self.cacheExtra[key] = ogVal
            }
        } else {
            self.cacheExtra.removeObject(forKey: key)
        }
    }
    
    // MARK: actions
    func mgPullKeys(_ keys: [String], enableValue: Int = 1) {
        for key in keys {
            disableBooleanExtraKey(key, enableValue: enableValue)
        }
    }
    
    func isKeyEnabled(_ key: String, enableValue: Int = 1) -> Bool {
        if let num = self.cacheExtra[key] as? NSNumber, num.intValue == enableValue {
            return true
        }
        if case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict),
           let slotIdx = layout.slotIndex(forKey: key),
           layout.validateSingleBooleanSlot(slotIdx, in: data),
           data[slotIdx * 8] == 1 {
            let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
            let origVal = MGCacheDataCoordinator.shared.originalSlotValue(forKey: key, layout: layout, savedOriginalDict: savedOrig) ?? false
            if !origVal {
                return true
            }
        }
        return false
    }

    func isEnabled(_ keys: [String], enableValue: Int = 1) -> Bool {
        guard !keys.isEmpty else { return false }
        return keys.allSatisfy { self.isKeyEnabled($0, enableValue: enableValue) }
    }
    
    func strVal(forKey key: String) -> String {
        let value = self.cacheExtra[key] as? String ?? ""
        return value
    }
    
    // MARK: bindings
    func mgKeyBinding(_ keys: [String], defaultValue: Int = 0, enableValue: Int = 1) -> Binding<Bool> {
        return Binding(get: {
            guard !keys.isEmpty else {
                return false
            }
            return keys.allSatisfy { self.isKeyEnabled($0, enableValue: enableValue) }
        }, set: { enabled in
            self.objectWillChange.send()
            for key in keys {
                if enabled {
                    self.cacheExtra[key] = enableValue
                } else {
                    self.disableBooleanExtraKey(key, enableValue: enableValue)
                }
            }
            // Dual-write CacheData slot if this key also has a valid boolean slot in CacheData
            // (bypasses libMobileGestalt's _MGCacheSetValueForKey tbnz validity short-circuit)
            if case .success((let layout, var data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
                let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
                var touchedSlot = false
                for key in keys {
                    if let slotIdx = layout.featureSlotIndices[key],
                       layout.validateSingleBooleanSlot(slotIdx, in: data) {
                        if enabled {
                            data[slotIdx * 8] = (enableValue != 0) ? 1 : 0
                        } else {
                            let origVal = MGCacheDataCoordinator.shared.originalSlotValue(forKey: key, layout: layout, savedOriginalDict: savedOrig) ?? false
                            data[slotIdx * 8] = origVal ? 1 : 0
                        }
                        touchedSlot = true
                    }
                }
                if touchedSlot {
                    let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
                    testDict["CacheData"] = data
                    if case .success = layout.validatePlist(testDict) {
                        self.mgCurrentDict["CacheData"] = data
                    }
                }
            }
        })
    }
    
    func mgTrollPadBinding() -> Binding<Bool> {
        return Binding(get: {
            guard let firstKey = MGKey.ipadosCacheEx.first else {
                return false
            }
            return (self.cacheExtra[firstKey] as? NSNumber)?.intValue == 1
        }, set: { enabled in
            if enabled {
                Alertinator.shared.alert(
                    title: L("安全护栏已拦截高危操作！"),
                    body: L("在 iPhone 上强制启用 iPadOS 界面需篡改未经验证的 CacheData 偏移，在锁屏密码或横竖屏切换时极易引发无限白苹果重启与触控冻结，防白苹果护栏已永久禁用该功能。")
                )
            } else {
                self.objectWillChange.send()
                for key in MGKey.ipadosCacheEx {
                    self.disableBooleanExtraKey(key, enableValue: 1)
                }
            }
        })
    }
    
    var preferredRegionUnlockMode: MGRegionUnlockMode {
        get {
            let raw = UserDefaults.standard.string(forKey: MGRegionUnlockMode.defaultsKey) ?? MGRegionUnlockMode.fullUS.rawValue
            return MGRegionUnlockMode(rawValue: raw) ?? .fullUS
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: MGRegionUnlockMode.defaultsKey)
        }
    }

    var currentRegionUnlockMode: MGRegionUnlockMode {
        if (self.cacheExtra[MGKey.regionCode] as? String) == "LL" {
            return ((self.cacheExtra[MGKey.regionSysconfig] as? String) == "LL/A") ? .fullUS : .regionCodeOnly
        }
        return preferredRegionUnlockMode
    }

    func isConfirmedChinaHardwareFromCacheData() -> Bool {
        // 1. Live uncached SysCfg hardware probe (slot = -1): stays true on CH/A boards even if MobileGestalt.plist was pre-modified
        if mgQueryLiveBool(forKey: "0L5PkT61qoH1b/B1USWqjQ") == true ||
           mgQueryLiveBool(forKey: "RegionalBehaviorChinaBrick") == true {
            return true
        }
        // 2. Dedicated China dual-SIM board ProductTypes
        let prodType = originalHardwareProductType()
        if ["iPhone19,6", "iPhone19,7", "iPhone19,8"].contains(prodType) {
            return true
        }
        // 3. Cached green-tea / wapi baseline flags
        let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
        if case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict, checkWapiSlot: true) {
            if let origFlags = MGCacheDataCoordinator.shared.originalFlags(for: layout, savedOriginalDict: savedOrig) {
                if origFlags.greenTea || origFlags.wapi == true {
                    return true
                }
            }
            if let wOff = layout.wapiOffset, data[wOff] == 1 {
                return true
            }
        }
        return false
    }

    private func restoreNonUSRegionSysconfig() {
        if let ogSys = originalCacheExtraValue(forKey: MGKey.regionSysconfig) as? String, !ogSys.isEmpty {
            if ogSys == "LL/A" {
                if isConfirmedChinaHardwareFromCacheData() {
                    self.cacheExtra[MGKey.regionSysconfig] = "CH/A"
                } else {
                    self.cacheExtra.removeObject(forKey: MGKey.regionSysconfig)
                }
            } else {
                self.cacheExtra[MGKey.regionSysconfig] = ogSys
            }
        } else if isConfirmedChinaHardwareFromCacheData() {
            self.cacheExtra[MGKey.regionSysconfig] = "CH/A"
        } else {
            self.cacheExtra.removeObject(forKey: MGKey.regionSysconfig)
        }
    }

    private func restoreNonUSRegulatoryModel() {
        let prodType = originalHardwareProductType()
        if let ogReg = originalCacheExtraValue(forKey: MGKey.regModelNumber) as? String, !ogReg.isEmpty {
            if let usModel = usRegulatoryModelNumber(productType: prodType, originalRegModel: ""),
               ogReg == usModel {
                if isConfirmedChinaHardwareFromCacheData(),
                   let cnModel = chinaRegulatoryModelNumber(productType: prodType) {
                    self.cacheExtra[MGKey.regModelNumber] = cnModel
                } else {
                    self.cacheExtra.removeObject(forKey: MGKey.regModelNumber)
                }
            } else {
                self.cacheExtra[MGKey.regModelNumber] = ogReg
            }
        } else if isConfirmedChinaHardwareFromCacheData(),
                  let cnModel = chinaRegulatoryModelNumber(productType: prodType) {
            self.cacheExtra[MGKey.regModelNumber] = cnModel
        } else {
            self.cacheExtra.removeObject(forKey: MGKey.regModelNumber)
        }
    }

    func mgRegionRestrictionsBinding() -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                return self.cacheExtra[MGKey.regionCode] as? String == "LL"
            },
            set: { enabled in
                self.objectWillChange.send()
                if enabled {
                    Alertinator.shared.alert(title: L("解除地区限制提示"), body: MGMsg.region)
                    self.applyRegionUnlock(mode: self.preferredRegionUnlockMode)
                } else {
                    if let ogCode = self.originalCacheExtraValue(forKey: MGKey.regionCode) as? String, !ogCode.isEmpty {
                        if ogCode == "LL" {
                            // Never bounce back to "LL" when OriginalGestalt.plist was captured on a pre-modified device (#93)
                            if self.isConfirmedChinaHardwareFromCacheData() {
                                self.cacheExtra[MGKey.regionCode] = "CH"
                            } else {
                                self.cacheExtra.removeObject(forKey: MGKey.regionCode)
                            }
                        } else {
                            self.cacheExtra[MGKey.regionCode] = ogCode
                        }
                    } else if self.isConfirmedChinaHardwareFromCacheData() {
                        self.cacheExtra[MGKey.regionCode] = "CH"
                    } else {
                        self.cacheExtra.removeObject(forKey: MGKey.regionCode)
                    }
                    if raveSupported() {
                        self.cacheExtra.removeObject(forKey: MGKey.regionInfo)
                    } else {
                        self.restoreOrRemoveKey(MGKey.regionInfo)
                    }
                    self.restoreNonUSRegionSysconfig()
                    self.restoreNonUSRegulatoryModel()
                }
            }
        )
    }

    func mgRegionUnlockModeBinding() -> Binding<MGRegionUnlockMode> {
        return Binding<MGRegionUnlockMode>(
            get: {
                return self.currentRegionUnlockMode
            },
            set: { newMode in
                self.objectWillChange.send()
                self.preferredRegionUnlockMode = newMode
                if (self.cacheExtra[MGKey.regionCode] as? String) == "LL" {
                    self.applyRegionUnlock(mode: newMode)
                }
            }
        )
    }

    func applyRegionUnlock(mode: MGRegionUnlockMode) {
        self.cacheExtra[MGKey.regionCode] = "LL"
        switch mode {
        case .fullUS:
            self.cacheExtra[MGKey.regionSysconfig] = "LL/A"
            if !raveSupported(), self.originalCacheExtraValue(forKey: MGKey.regionInfo) != nil {
                self.cacheExtra[MGKey.regionInfo] = "LL/A"
            } else {
                self.cacheExtra.removeObject(forKey: MGKey.regionInfo)
            }
            // Always prefer true factory hardware ProductType so model spoofing never mismatches US A-model number
            let prodType = originalHardwareProductType()
            let ogRegModel = (self.originalCacheExtraValue(forKey: MGKey.regModelNumber) as? String) ?? (self.cacheExtra[MGKey.regModelNumber] as? String) ?? ""
            if let usModel = usRegulatoryModelNumber(productType: prodType, originalRegModel: ogRegModel) {
                self.cacheExtra[MGKey.regModelNumber] = usModel
            }
        case .regionCodeOnly:
            if raveSupported() {
                self.cacheExtra.removeObject(forKey: MGKey.regionInfo)
            } else {
                self.restoreOrRemoveKey(MGKey.regionInfo)
            }
            self.restoreNonUSRegionSysconfig()
            self.restoreNonUSRegulatoryModel()
        }
    }

    func applyUSRegionAndRegulatoryModel() {
        applyRegionUnlock(mode: .fullUS)
    }
    
    func mgRegModelBinding() -> Binding<String> {
        return Binding<String>(
            get: {
                return self.cacheExtra[MGKey.regModelNumber] as? String ?? ""
            },
            set: { newValue in
                self.objectWillChange.send()
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    self.restoreOrRemoveKey(MGKey.regModelNumber)
                } else {
                    self.cacheExtra[MGKey.regModelNumber] = trimmed
                }
            }
        )
    }

    func mgSiriAIModeBinding() -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                return (self.cacheExtra[MGKey.siriMode] as? NSNumber)?.intValue == 2
            },
            set: { enabled in
                self.objectWillChange.send()
                if enabled {
                    self.cacheExtra[MGKey.siriMode] = NSNumber(value: 2)
                } else {
                    self.restoreOrRemoveKey(MGKey.siriMode)
                }
            }
        )
    }

    // MARK: - Dynamic CacheData Resolution & Strictly Gated Bindings

    func canModifyGreenTeaCache() -> Bool {
        if case .success = MGCacheDataCoordinator.shared.resolveValidated(for: mgCurrentDict) {
            return true
        }
        return false
    }

    func canModifyWapiCache() -> Bool {
        if case .success((let layout, _)) = MGCacheDataCoordinator.shared.resolveValidated(for: mgCurrentDict, checkWapiSlot: true),
           layout.wapiOffset != nil {
            return true
        }
        return false
    }

    func canModifyFeatureSlot(_ keys: [String]) -> Bool {
        guard !keys.isEmpty,
              case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: mgCurrentDict) else {
            return false
        }
        return keys.allSatisfy { key in
            guard let slotIdx = layout.featureSlotIndices[key] else { return false }
            return layout.validateSingleBooleanSlot(slotIdx, in: data)
        }
    }

    func isFeatureSlotNativeEnabled(_ keys: [String]) -> Bool {
        guard !keys.isEmpty,
              case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: mgCurrentDict) else {
            return false
        }
        let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
        return keys.allSatisfy { key in
            guard let slotIdx = layout.featureSlotIndices[key],
                  layout.validateSingleBooleanSlot(slotIdx, in: data) else {
                return false
            }
            return MGCacheDataCoordinator.shared.originalSlotValue(forKey: key, layout: layout, savedOriginalDict: savedOrig) == true
        }
    }

    func mgFeatureSlotBinding(_ keys: [String], infoTitle: String? = nil, infoMessage: String? = nil) -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                guard !keys.isEmpty,
                      case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) else {
                    return false
                }
                return keys.allSatisfy { key in
                    guard let slotIdx = layout.featureSlotIndices[key],
                          layout.validateSingleBooleanSlot(slotIdx, in: data) else {
                        return false
                    }
                    return data[slotIdx * 8] == 1
                }
            },
            set: { enabled in
                switch MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
                case .failure(let err):
                    Alertinator.shared.alert(title: L("动态解析失败，已拒绝修改！"), body: err.localizedDescription)
                case .success((let layout, var data)):
                    let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
                    for key in keys {
                        guard let slotIdx = layout.featureSlotIndices[key],
                              layout.validateSingleBooleanSlot(slotIdx, in: data) else {
                            Alertinator.shared.alert(title: L("当前系统不支持该槽位！"), body: L("未能在当前系统库与缓存中验证槽位 \(key) 的有效性，已拒绝修改。"))
                            return
                        }
                        if enabled {
                            data[slotIdx * 8] = 1
                        } else {
                            let origVal = MGCacheDataCoordinator.shared.originalSlotValue(forKey: key, layout: layout, savedOriginalDict: savedOrig) ?? false
                            data[slotIdx * 8] = origVal ? 1 : 0
                        }
                    }

                    let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
                    if let testExtra = testDict["CacheExtra"] as? NSMutableDictionary {
                        for key in keys {
                            testExtra.removeObject(forKey: key)
                        }
                    }
                    testDict["CacheData"] = data
                    switch layout.validatePlist(testDict) {
                    case .failure(let err):
                        Alertinator.shared.alert(title: L("缓存数据校验未通过，已拒绝修改！"), body: err.localizedDescription)
                    case .success:
                        self.objectWillChange.send()
                        for key in keys {
                            self.cacheExtra.removeObject(forKey: key)
                        }
                        self.mgCurrentDict["CacheData"] = data
                    }
                }
            }
        )
    }

    func canModifySlotRules(_ rules: [MGSlotRule]) -> Bool {
        guard !rules.isEmpty,
              case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: mgCurrentDict) else {
            return false
        }
        var matchedCount = 0
        for rule in rules {
            if let slotIdx = layout.featureSlotIndices[rule.key],
               layout.validateSingleBooleanSlot(slotIdx, in: data) {
                matchedCount += 1
            } else if rule.required {
                return false
            }
        }
        return matchedCount > 0
    }

    func isSlotRulesNativeSatisfied(_ rules: [MGSlotRule]) -> Bool {
        guard !rules.isEmpty,
              case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: mgCurrentDict) else {
            return false
        }
        let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
        var resolvedAny = false
        for rule in rules {
            guard let slotIdx = layout.featureSlotIndices[rule.key],
                  layout.validateSingleBooleanSlot(slotIdx, in: data) else {
                if rule.required { return false }
                continue
            }
            resolvedAny = true
            guard let origVal = MGCacheDataCoordinator.shared.originalSlotValue(forKey: rule.key, layout: layout, savedOriginalDict: savedOrig),
                  origVal == rule.targetValue else {
                return false
            }
        }
        return resolvedAny
    }

    func mgSlotRulesBinding(_ rules: [MGSlotRule]) -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                guard !rules.isEmpty,
                      case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) else {
                    return false
                }
                var resolvedAny = false
                for rule in rules {
                    guard let slotIdx = layout.featureSlotIndices[rule.key],
                          layout.validateSingleBooleanSlot(slotIdx, in: data) else {
                        if rule.required { return false }
                        continue
                    }
                    resolvedAny = true
                    let currentBit = (data[slotIdx * 8] == 1)
                    if currentBit != rule.targetValue {
                        return false
                    }
                }
                return resolvedAny
            },
            set: { enabled in
                switch MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
                case .failure(let err):
                    Alertinator.shared.alert(title: L("动态解析失败，已拒绝修改！"), body: err.localizedDescription)
                case .success((let layout, var data)):
                    let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
                    var touchedKeys: [String] = []
                    for rule in rules {
                        guard let slotIdx = layout.featureSlotIndices[rule.key],
                              layout.validateSingleBooleanSlot(slotIdx, in: data) else {
                            if rule.required {
                                Alertinator.shared.alert(title: L("当前系统不支持该实验性槽位！"), body: L("未能在当前系统库与缓存中验证槽位 \(rule.key) 的有效性，已拒绝修改。"))
                                return
                            }
                            continue
                        }
                        if enabled {
                            data[slotIdx * 8] = rule.targetValue ? 1 : 0
                        } else {
                            let origVal = MGCacheDataCoordinator.shared.originalSlotValue(forKey: rule.key, layout: layout, savedOriginalDict: savedOrig) ?? (!rule.targetValue)
                            data[slotIdx * 8] = origVal ? 1 : 0
                        }
                        touchedKeys.append(rule.key)
                    }
                    guard !touchedKeys.isEmpty else { return }

                    let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
                    if let testExtra = testDict["CacheExtra"] as? NSMutableDictionary {
                        for key in touchedKeys {
                            testExtra.removeObject(forKey: key)
                        }
                    }
                    testDict["CacheData"] = data
                    switch layout.validatePlist(testDict) {
                    case .failure(let err):
                        Alertinator.shared.alert(title: L("缓存数据校验未通过，已拒绝修改！"), body: err.localizedDescription)
                    case .success:
                        self.objectWillChange.send()
                        for key in touchedKeys {
                            self.cacheExtra.removeObject(forKey: key)
                        }
                        self.mgCurrentDict["CacheData"] = data
                    }
                }
            }
        )
    }

    func isSiriHubConflictActive() -> Bool {
        if (self.cacheExtra[MGKey.siriHub] as? NSNumber)?.intValue == 1 {
            return true
        }
        if case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict),
           let slotIdx = layout.featureSlotIndices[MGKey.siriHub],
           layout.validateSingleBooleanSlot(slotIdx, in: data),
           data[slotIdx * 8] == 1 {
            let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
            let origVal = MGCacheDataCoordinator.shared.originalSlotValue(forKey: MGKey.siriHub, layout: layout, savedOriginalDict: savedOrig) ?? false
            return !origVal
        }
        return false
    }

    func mgSafeSiriHubGuardrailBinding() -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                return self.isSiriHubConflictActive()
            },
            set: { enabled in
                if enabled {
                    Alertinator.shared.alert(
                        title: L("安全护栏已拦截冲突开关！"),
                        body: MGMsg.expSiriHubInfo
                    )
                    return
                }
                let groupKeys = [MGKey.siriHub, MGKey.onDeviceSiri, MGKey.modelPruning]
                switch MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
                case .failure:
                    self.objectWillChange.send()
                    for k in groupKeys {
                        self.disableBooleanExtraKey(k, enableValue: 1)
                    }
                case .success((let layout, var data)):
                    let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
                    for k in groupKeys {
                        if let slotIdx = layout.featureSlotIndices[k],
                           layout.validateSingleBooleanSlot(slotIdx, in: data) {
                            // Never re-enable siriHub on iPhone/iPad even if OriginalGestalt was polluted
                            let origVal: Bool
                            if k == MGKey.siriHub {
                                origVal = false
                            } else {
                                origVal = MGCacheDataCoordinator.shared.originalSlotValue(forKey: k, layout: layout, savedOriginalDict: savedOrig) ?? false
                            }
                            data[slotIdx * 8] = origVal ? 1 : 0
                        }
                    }
                    let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
                    if let testExtra = testDict["CacheExtra"] as? NSMutableDictionary {
                        for k in groupKeys {
                            testExtra.removeObject(forKey: k)
                        }
                    }
                    testDict["CacheData"] = data
                    if case .success = layout.validatePlist(testDict) {
                        self.objectWillChange.send()
                        for k in groupKeys {
                            self.cacheExtra.removeObject(forKey: k)
                        }
                        self.mgCurrentDict["CacheData"] = data
                    }
                }
            }
        )
    }

    func isPersonalTranslatorAccidentallyDisabled() -> Bool {
        guard isNativePersonalTranslatorHD() else { return false }
        if let num = self.cacheExtra[MGKey.personalTranslator] as? NSNumber, num.intValue == 0 {
            return true
        }
        if case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict),
           let slotIdx = layout.featureSlotIndices[MGKey.personalTranslator],
           layout.validateSingleBooleanSlot(slotIdx, in: data),
           data[slotIdx * 8] == 0 {
            return true
        }
        return false
    }

    func isAdvAppleIntellConflictActive() -> Bool {
        if isAdvAppleIntellHD() {
            return false
        }
        for key in MGKey.advAppIntellKeys {
            if self.cacheExtra[key] != nil {
                return true
            }
        }
        if case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
            let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
            for key in MGKey.advAppIntellKeys {
                if let slotIdx = layout.featureSlotIndices[key],
                   layout.validateSingleBooleanSlot(slotIdx, in: data) {
                    let curVal = (data[slotIdx * 8] == 1)
                    let nativeVal = isAdvAISlotNativeTrue(key, layout: layout, savedOrig: savedOrig)
                    if curVal != nativeVal {
                        return true
                    }
                }
            }
        }
        return false
    }

    func mgSafeAdvAppleIntellGuardrailBinding() -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                return self.isAdvAppleIntellConflictActive()
            },
            set: { enabled in
                if enabled {
                    Alertinator.shared.alert(
                        title: L("安全护栏已拦截冲突开关！"),
                        body: MGMsg.advAppleIntell
                    )
                    return
                }
                switch MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
                case .failure:
                    self.objectWillChange.send()
                    for k in MGKey.advAppIntellKeys {
                        self.disableBooleanExtraKey(k, enableValue: 1)
                    }
                case .success((let layout, var data)):
                    let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
                    for k in MGKey.advAppIntellKeys {
                        if let slotIdx = layout.featureSlotIndices[k],
                           layout.validateSingleBooleanSlot(slotIdx, in: data) {
                            let nativeVal = isAdvAISlotNativeTrue(k, layout: layout, savedOrig: savedOrig)
                            data[slotIdx * 8] = nativeVal ? 1 : 0
                        }
                    }
                    let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
                    if let testExtra = testDict["CacheExtra"] as? NSMutableDictionary {
                        for k in MGKey.advAppIntellKeys {
                            testExtra.removeObject(forKey: k)
                        }
                    }
                    testDict["CacheData"] = data
                    if case .success = layout.validatePlist(testDict) {
                        self.objectWillChange.send()
                        for k in MGKey.advAppIntellKeys {
                            self.cacheExtra.removeObject(forKey: k)
                        }
                        self.mgCurrentDict["CacheData"] = data
                    }
                }
            }
        )
    }

    func applyAppleIntelligenceOneClickFix() {
        self.objectWillChange.send()
        // 1. Apply user's selected region unlock mode (defaults to full US LL + LL/A + Axxxx; respects LL-only mode if selected)
        self.applyRegionUnlock(mode: self.currentRegionUnlockMode)
        // 2. Clear conflicting InternalInstall / InternalBuild / SiriHub / non-native AdvAI CacheExtra flags
        self.mgPullKeys([MGKey.intInstall, MGKey.intBuild, MGKey.siriHub] + MGKey.advAppIntellKeys)
        // 3. Unlock Mainland China green-tea / not-green-tea slots if originally restricted, and heal accidental SiriHub / AdvAI toggles
        if case .success((let layout, var data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
            let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
            let origFlags = MGCacheDataCoordinator.shared.originalFlags(for: layout, savedOriginalDict: savedOrig)
            let ogRegion = (self.originalCacheExtraValue(forKey: MGKey.regionCode) as? String) ?? ""
            if ogRegion == "CH" || ogRegion == "ZA" || origFlags?.greenTea == true || data[layout.greenTeaOffset] == 1 {
                data[layout.greenTeaOffset] = 0
                data[layout.notGreenTeaOffset] = 1
            }
            if let siriHubSlot = layout.featureSlotIndices[MGKey.siriHub],
               layout.validateSingleBooleanSlot(siriHubSlot, in: data),
               data[siriHubSlot * 8] == 1 {
                let origSiriHub = MGCacheDataCoordinator.shared.originalSlotValue(forKey: MGKey.siriHub, layout: layout, savedOriginalDict: savedOrig) ?? false
                if !origSiriHub {
                    data[siriHubSlot * 8] = 0
                    for k in [MGKey.onDeviceSiri, MGKey.modelPruning] {
                        if let idx = layout.featureSlotIndices[k], layout.validateSingleBooleanSlot(idx, in: data) {
                            let origV = MGCacheDataCoordinator.shared.originalSlotValue(forKey: k, layout: layout, savedOriginalDict: savedOrig) ?? false
                            data[idx * 8] = origV ? 1 : 0
                        }
                    }
                }
            }
            // Heal non-native Personal Translator / Audio Intelligence slots while preserving native Audio Intelligence (1) on iPhone 18 Pro series
            if !isAdvAppleIntellHD() {
                for key in MGKey.advAppIntellKeys {
                    if let slotIdx = layout.featureSlotIndices[key],
                       layout.validateSingleBooleanSlot(slotIdx, in: data) {
                        let nativeVal = isAdvAISlotNativeTrue(key, layout: layout, savedOrig: savedOrig)
                        data[slotIdx * 8] = nativeVal ? 1 : 0
                    }
                    self.cacheExtra.removeObject(forKey: key)
                }
            }
            // 4. For non-native AI hardware, enable AI keys in both CacheExtra & CacheData slots
            if !isAppleIntellHD() {
                for key in MGKey.appIntellAllKeys {
                    self.cacheExtra[key] = 1
                    if let slotIdx = layout.featureSlotIndices[key], layout.validateSingleBooleanSlot(slotIdx, in: data) {
                        data[slotIdx * 8] = 1
                    }
                }
            }
            let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
            testDict["CacheData"] = data
            if case .success = layout.validatePlist(testDict) {
                self.mgCurrentDict["CacheData"] = data
            }
        } else if !isAppleIntellHD() {
            for key in MGKey.appIntellAllKeys {
                self.cacheExtra[key] = 1
            }
        }
    }

    func isAdvAppleIntellStagedOrActive() -> Bool {
        return isAdvAppleIntellConflictActive()
    }

    func cacheResolutionFailureReason() -> String? {
        switch MGCacheDataCoordinator.shared.resolveValidated(for: mgCurrentDict) {
        case .success:
            return nil
        case .failure(let err):
            return err.localizedDescription
        }
    }

    func mgChinaRestrictionCacheBinding() -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                guard case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) else {
                    return false
                }
                return data[layout.greenTeaOffset] == 0 && data[layout.notGreenTeaOffset] == 1
            },
            set: { enabled in
                switch MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict) {
                case .failure(let err):
                    print(L("[!] (mg-cache) 拒绝修改 green-tea：\(err.localizedDescription)"))
                    Alertinator.shared.alert(title: L("动态解析失败，已拒绝修改！"), body: err.localizedDescription)
                case .success((let layout, var data)):
                    let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
                    if enabled {
                        data[layout.greenTeaOffset] = 0
                        data[layout.notGreenTeaOffset] = 1
                    } else {
                        if let orig = MGCacheDataCoordinator.shared.originalFlags(for: layout, savedOriginalDict: savedOrig),
                           !(orig.greenTea == false && orig.notGreenTea == true) {
                            data[layout.greenTeaOffset] = orig.greenTea ? 1 : 0
                            data[layout.notGreenTeaOffset] = orig.notGreenTea ? 1 : 0
                        } else {
                            data[layout.greenTeaOffset] = 1
                            data[layout.notGreenTeaOffset] = 0
                        }
                    }

                    let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
                    testDict["CacheData"] = data
                    switch layout.validatePlist(testDict) {
                    case .failure(let err):
                        print(L("[!] (mg-cache) 修改后自检未通过，拒绝修改：\(err.localizedDescription)"))
                        Alertinator.shared.alert(title: L("缓存数据校验未通过，已拒绝修改！"), body: err.localizedDescription)
                    case .success:
                        self.objectWillChange.send()
                        self.mgCurrentDict["CacheData"] = data
                    }
                }
            }
        )
    }

    func mgWapiWifiBinding() -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                guard case .success((let layout, let data)) = MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict, checkWapiSlot: true),
                      let wOff = layout.wapiOffset else {
                    return false
                }
                return data[wOff] == 0
            },
            set: { enabled in
                switch MGCacheDataCoordinator.shared.resolveValidated(for: self.mgCurrentDict, checkWapiSlot: true) {
                case .failure(let err):
                    print(L("[!] (mg-cache) 拒绝修改 wapi：\(err.localizedDescription)"))
                    Alertinator.shared.alert(title: L("动态解析失败，已拒绝修改！"), body: err.localizedDescription)
                case .success((let layout, var data)):
                    guard let wOff = layout.wapiOffset else {
                        Alertinator.shared.alert(title: L("动态解析失败，已拒绝修改！"), body: L("当前系统库未能唯一解析 wapi 槽位偏移。"))
                        return
                    }
                    let savedOrig = NSDictionary(contentsOf: MGURL.savedGestaltURL)
                    if enabled {
                        data[wOff] = 0
                    } else {
                        if let orig = MGCacheDataCoordinator.shared.originalFlags(for: layout, savedOriginalDict: savedOrig),
                           let origWapi = orig.wapi,
                           origWapi == true {
                            data[wOff] = 1
                        } else {
                            data[wOff] = 1
                        }
                    }

                    let testDict = NSMutableDictionary(dictionary: self.mgCurrentDict)
                    testDict["CacheData"] = data
                    switch layout.validatePlist(testDict, checkWapiSlot: true) {
                    case .failure(let err):
                        print(L("[!] (mg-cache) 修改后自检未通过，拒绝修改：\(err.localizedDescription)"))
                        Alertinator.shared.alert(title: L("缓存数据校验未通过，已拒绝修改！"), body: err.localizedDescription)
                    case .success:
                        self.objectWillChange.send()
                        self.mgCurrentDict["CacheData"] = data
                        if enabled {
                            Alertinator.shared.alert(title: L("无线局域网改 Wi-Fi 重要提示"), body: MGMsg.wapiToWifi)
                        }
                    }
                }
            }
        )
    }
    
    // MARK: particular non-binded modifications
    // Disabled permanently by anti-bootloop security audit (SEC-M3-01): blind regex CacheData slicing causes soft-bricks.
    func mgSetiPadOS(enable: Bool) -> Bool {
        print("[!] (mg) blocked unsafe mgSetiPadOS regex CacheData mutation")
        return false
    }
}
