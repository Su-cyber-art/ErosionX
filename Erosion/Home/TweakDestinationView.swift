// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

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
        case .customRingtones:
            RingtoneMakerView()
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
        case .aiGatewayDiagnostics:
            AppleIntelligenceDiagView()
        case .appGroupHub:
            AppGroupHubView()
        case .voiceMemosAI:
            VoiceMemosAIView()
        case .agentBridge:
            AgentBridgeView()
        }
    }
}
