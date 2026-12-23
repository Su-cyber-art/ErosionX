// SPDX-License-Identifier: GPL-3.0-only
//
//  BackupsView.swift
//  Unified center for all in-place system backups across Facet tools.
//  Because backups live inside their original /private/var/mobile/Library/...
//  directories, they remain intact and restorable even if Facet is deleted and reinstalled.
//

import SwiftUI
import UIKit

struct BackupsView: View {
    @EnvironmentObject private var mgr: ErosionManager
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var springboard: SpringBoardModel
    @EnvironmentObject private var statusBar: StatusBarModel
    @EnvironmentObject private var tones: ToneModel
    @EnvironmentObject private var iconTheme: IconThemeModel
    @EnvironmentObject private var badges: BadgeModel
    @EnvironmentObject private var homeOrganizer: HomeOrganizerModel
    @ObservedObject private var stagingVault = APFSStagingVault.shared

    @State private var refreshTick = UUID()
    @State private var mgLocalBackupValid = false
    @State private var mgSystemVaultSynced = false
    @State private var mgBackupBuild: String = ""

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private func formatDate(_ date: Date?) -> String? {
        guard let date else { return nil }
        return Self.dateFormatter.string(from: date)
    }

    private var hasAnyBackup: Bool {
        !homeOrganizer.snapshots.isEmpty
            || homeOrganizer.hasOriginalBackup
            || !model.backups.isEmpty
            || iconTheme.hasLayoutBackup
            || badges.hasBackup
            || statusBar.hasBackup
            || springboard.hasBackup
            || tones.hasBackup
            || CarPlayWallpaperStore.hasAnyBackup
    }

    var body: some View {
        let _ = refreshTick
        List {
            coreVaultsSection

            if !homeOrganizer.snapshots.isEmpty || homeOrganizer.hasOriginalBackup {
                Section(FL("AI Home Organizer")) {
                    ForEach(homeOrganizer.snapshots) { snap in
                        SnapshotRestoreRow(
                            snap: snap,
                            dateText: Self.dateFormatter.string(from: snap.createdAt),
                            busy: homeOrganizer.busy
                        ) {
                            Task { await homeOrganizer.restoreSnapshot(snap) }
                        } onDelete: {
                            homeOrganizer.deleteSnapshot(snap)
                        }
                    }

                    if homeOrganizer.hasOriginalBackup {
                        SystemBackupActionRow(
                            symbol: "square.grid.3x3.topleft.filled",
                            tint: .indigo,
                            title: FL("Restore Original Layout"),
                            subtitle: formatDate(homeOrganizer.originalBackupDate),
                            busy: homeOrganizer.busy
                        ) {
                            Task { await homeOrganizer.restoreOriginal() }
                        }
                    }
                }
            }

            if !model.backups.isEmpty {
                Section(FL("Wallet Card Face")) {
                    ForEach(model.backups) { entry in
                        BackupRow(
                            entry: entry,
                            dateText: Self.dateFormatter.string(from: entry.createdAt),
                            onRestore: {
                                Task { await model.restore(entry) }
                            },
                            onDelete: {
                                model.deleteBackup(entry)
                            }
                        )
                    }
                }
            }

            if iconTheme.hasLayoutBackup {
                Section(FL("Custom App Icons")) {
                    let countText = iconTheme.records.isEmpty
                        ? nil
                        : String(format: FL("%d apps"), iconTheme.records.count)
                    let sub = [formatDate(iconTheme.backupDate), countText]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                    SystemBackupActionRow(
                        symbol: "app.badge.checkmark.fill",
                        tint: .pink,
                        title: FL("Remove All Custom Icons & Restore Layout"),
                        subtitle: sub.isEmpty ? nil : sub,
                        busy: iconTheme.busy
                    ) {
                        Task { await iconTheme.restoreAll(originalLayout: true) }
                    }
                }
            }

            if badges.hasBackup {
                Section(FL("App Badges")) {
                    let snap = badges.backupSnapshot
                    let sub = [
                        formatDate(snap?.createdAt),
                        snap.map { String(format: FL("%d apps"), $0.badges.count) },
                    ].compactMap { $0 }.joined(separator: " · ")
                    SystemBackupActionRow(
                        symbol: "1.circle.fill",
                        tint: .red,
                        title: FL("Restore backed-up app badges"),
                        subtitle: sub.isEmpty ? nil : sub,
                        busy: badges.busy
                    ) {
                        Task { await badges.restoreBackup() }
                    }
                }
            }

            if statusBar.hasBackup {
                Section(FL("Status Bar")) {
                    SystemBackupActionRow(
                        symbol: "wifi",
                        tint: .blue,
                        title: FL("Restore original status bar"),
                        subtitle: formatDate(statusBar.backupDate),
                        busy: statusBar.busy
                    ) {
                        Task { await statusBar.restoreOriginal() }
                    }
                }
            }

            if springboard.hasBackup(for: [.camera]) {
                Section(FL("Camera")) {
                    SystemBackupActionRow(
                        symbol: "camera.aperture",
                        tint: .orange,
                        title: FL("Restore original preferences"),
                        subtitle: formatDate(springboard.backupDate(for: [.camera])),
                        busy: springboard.busy
                    ) {
                        Task { await springboard.restoreOriginal(domains: [.camera]) }
                    }
                }
            }

            if springboard.hasBackup(for: [.sharingd]) {
                Section(FL("AirDrop")) {
                    SystemBackupActionRow(
                        symbol: "airplayaudio",
                        tint: .cyan,
                        title: FL("Restore original AirDrop settings"),
                        subtitle: formatDate(springboard.backupDate(for: [.sharingd])),
                        busy: springboard.busy
                    ) {
                        Task { await springboard.restoreOriginal(domains: [.sharingd]) }
                    }
                }
            }

            if springboard.hasBackup(for: [.nanoRegistry]) {
                Section(FL("Watch Pairing")) {
                    SystemBackupActionRow(
                        symbol: "applewatch",
                        tint: .mint,
                        title: FL("Restore original Watch pairing settings"),
                        subtitle: formatDate(springboard.backupDate(for: [.nanoRegistry])),
                        busy: springboard.busy
                    ) {
                        Task { await springboard.restoreOriginal(domains: [.nanoRegistry]) }
                    }
                }
            }

            if CarPlayWallpaperStore.hasAnyBackup {
                Section(FL("CarPlay Wallpaper")) {
                    SystemBackupActionRow(
                        symbol: "car.fill",
                        tint: .green,
                        title: FL("Restore all original CarPlay wallpapers"),
                        subtitle: String(format: FL("%d backed-up slots"), CarPlayWallpaperStore.backedUpCount),
                        busy: false
                    ) {
                        Task.detached(priority: .userInitiated) {
                            _ = try? CarPlayWallpaperStore.restoreAll { FacetLog.shared.append("[carplay] \($0)") }
                            await MainActor.run { refreshTick = UUID() }
                        }
                    }
                }
            }

            let tweakDomains: Set<PlistDomain> = [
                .springboard, .globalPreferences, .uiKit, .coreAnimation, .pasteboard,
                .accessibility, .safari, .softwareUpdateServices, .mobileSoftwareUpdate,
                .coreMotion, .chronod
            ]
            if springboard.hasBackup(for: tweakDomains) {
                Section(FL("System Tweaks")) {
                    SystemBackupActionRow(
                        symbol: "switch.2",
                        tint: .teal,
                        title: FL("Restore original preferences"),
                        subtitle: formatDate(springboard.backupDate(for: tweakDomains)),
                        busy: springboard.busy
                    ) {
                        Task { await springboard.restoreOriginal(domains: tweakDomains) }
                    }
                }
            }

            if tones.hasBackup {
                Section(FL("Call Recording Tones")) {
                    SystemBackupActionRow(
                        symbol: "waveform.circle.fill",
                        tint: .purple,
                        title: FL("Restore original tones"),
                        subtitle: formatDate(tones.backupDate),
                        busy: tones.busy || tones.locked == true
                    ) {
                        Task { await tones.restore() }
                    }
                }
            }

            perContainerBackupToolsSection

            if !hasAnyBackup {
                Section {
                    ContentUnavailableView {
                        Label(
                            Bi("暂无待还原的系统美化项", "No Active Tweak Backups"),
                            systemImage: "checkmark.seal"
                        )
                    } description: {
                        Text(FL("All backups are saved in-place inside the target system directories, so they can still be restored after reinstalling Facet."))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    EmptyView()
                } footer: {
                    Text(FL("All backups are saved in-place inside the target system directories, so they can still be restored after reinstalling Facet."))
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("全站备份与恢复", "Backups & Recovery"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refreshBackupsOnly() }
        .task {
            await reloadAllInPlaceBackups()
        }
        .refreshable {
            await reloadAllInPlaceBackups()
        }
        .onAppear {
            refreshCoreVaultStates()
        }
        .overlay {
            if let active = activeBusyState {
                BusyOverlay(title: active.title, log: active.log)
            }
        }
        .alert(Brand.name, isPresented: Binding(
            get: { activeAlertMessage != nil },
            set: { if !$0 { clearAllAlerts() } }
        )) {
            if anyWantsRespring {
                Button(FL("Refresh SpringBoard")) {
                    clearAllAlerts()
                    model.respring()
                }
                Button(FL("Later"), role: .cancel) {
                    clearAllAlerts()
                }
            } else {
                Button(FL("OK")) {
                    clearAllAlerts()
                }
            }
        } message: {
            Text(activeAlertMessage ?? "")
        }
    }

    private var activeBusyState: (title: String, log: [String])? {
        if homeOrganizer.busy { return (homeOrganizer.busyTitle, homeOrganizer.log) }
        if model.busy { return (model.busyTitle, model.log) }
        if iconTheme.busy { return (iconTheme.busyTitle, iconTheme.log) }
        if badges.busy { return (badges.busyTitle, badges.log) }
        if statusBar.busy { return (statusBar.busyTitle, statusBar.log) }
        if springboard.busy { return (springboard.busyTitle, springboard.log) }
        if tones.busy { return (tones.busyTitle, tones.log) }
        return nil
    }

    private var activeAlertMessage: String? {
        homeOrganizer.alertMessage
            ?? model.alertMessage
            ?? iconTheme.alertMessage
            ?? badges.alertMessage
            ?? statusBar.alertMessage
            ?? springboard.alertMessage
            ?? tones.alertMessage
    }

    private var anyWantsRespring: Bool {
        homeOrganizer.suggestRespring
            || iconTheme.offerRespring
            || badges.suggestRespring
            || statusBar.offerRespring
            || springboard.suggestRespring
    }

    private func clearAllAlerts() {
        homeOrganizer.alertMessage = nil; homeOrganizer.suggestRespring = false
        model.alertMessage = nil
        iconTheme.alertMessage = nil; iconTheme.offerRespring = false
        badges.alertMessage = nil; badges.suggestRespring = false
        statusBar.alertMessage = nil; statusBar.offerRespring = false
        springboard.alertMessage = nil; springboard.suggestRespring = false
        tones.alertMessage = nil
        refreshTick = UUID()
    }

    private func reloadAllInPlaceBackups() async {
        refreshCoreVaultStates()
        stagingVault.reloadRecords()
        homeOrganizer.refreshSnapshots()
        await model.rescan(showSpinner: false)
        await iconTheme.refreshApps()
        await tones.refresh()
        refreshTick = UUID()
    }

    private func refreshCoreVaultStates() {
        let localOK = mgVerifyOriginalBackupIntegrity().0
        let sysOK = mgHasSyncedSystemVault()
        mgLocalBackupValid = localOK
        mgSystemVaultSynced = sysOK
        if localOK,
           let dict = NSDictionary(contentsOf: MGURL.savedGestaltURL),
           let ver = dict["CacheVersion"] as? String {
            mgBackupBuild = ver
        } else if sysOK,
                  let dict = NSDictionary(contentsOf: MGURL.systemVaultGestaltURL),
                  let ver = dict["CacheVersion"] as? String {
            mgBackupBuild = ver
        } else {
            mgBackupBuild = ""
        }
    }

    private var coreVaultsSection: some View {
        Section(Bi("核心金库与容器存档", "Core Vaults & App Archives")) {
            HStack(spacing: 12) {
                ToolIcon(
                    symbol: mgSystemVaultSynced
                        ? "checkmark.shield.fill"
                        : (mgLocalBackupValid ? "shield.lefthalf.filled" : "cpu.fill"),
                    tint: mgSystemVaultSynced ? .green : (mgLocalBackupValid ? Color.accentColor : .secondary)
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(Bi("MobileGestalt 原厂双金库", "MobileGestalt Factory Vault"))
                        .font(.subheadline.weight(.medium))
                    let buildTag = mgBackupBuild.isEmpty ? "" : " · Build \(mgBackupBuild)"
                    Text(
                        mgSystemVaultSynced
                            ? Bi("跨卸载双金库已同步\(buildTag)", "Dual-vault synced\(buildTag)")
                            : (mgLocalBackupValid
                                ? Bi("本地备份已校验\(buildTag)", "Local backup verified\(buildTag)")
                                : Bi("进入 MobileGestalt 页时自动建立", "Created automatically on first MobileGestalt load"))
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if mgLocalBackupValid || mgSystemVaultSynced {
                    Button {
                        promptMobileGestaltRestore()
                    } label: {
                        Text(FL("Restore"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)

            NavigationLink {
                AppDataBackupView()
            } label: {
                let staged = stagingVault.activeStagedItemsCount
                HStack(spacing: 12) {
                    ToolIcon(
                        symbol: "archivebox.fill",
                        tint: staged > 0 ? .orange : .teal
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("APFS 零空间应用存档暂存舱", "APFS App Data Staging Vault"))
                            .font(.subheadline.weight(.medium))
                        Text(
                            staged > 0
                                ? Bi("有 \(staged) 个暂存应用存档待还原", "\(staged) staged app archive(s) ready to restore")
                                : Bi("无待还原暂存项 · 点击管理应用存档", "Clean · Tap to backup or stage app data")
                        )
                        .font(.caption)
                        .foregroundStyle(staged > 0 ? Color.orange : .secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var perContainerBackupToolsSection: some View {
        Section(Bi("应用内原位 .bak 备份管理", "Per-App Container .bak Backups")) {
            NavigationLink {
                LaunchImagesView()
            } label: {
                HStack(spacing: 12) {
                    ToolIcon(symbol: "rectangle.portrait.on.rectangle.portrait.angled.fill", tint: .indigo, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("应用开屏启动图备份", "App Launch Screen Backups"))
                            .font(.subheadline)
                        Text(Bi("按应用在 SplashBoard 容器内查看与一键还原", "Inspect and restore per-app SplashBoard snapshots"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            NavigationLink {
                AppSoundReplacerView()
            } label: {
                HStack(spacing: 12) {
                    ToolIcon(symbol: "bell.and.waves.left.and.right.fill", tint: .orange, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("应用通知提示音 .bak 备份", "App Notification Sound Backups"))
                            .font(.subheadline)
                        Text(Bi("按应用还原已替换的通知音频原件", "Restore original notification audio per app"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            NavigationLink {
                LockScreenTool(refreshSpringBoard: { mgr.shouldRespring = true })
            } label: {
                HStack(spacing: 12) {
                    ToolIcon(symbol: "circle.grid.3x3.fill", tint: Color.accentColor, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("锁屏密码盘主题备份", "Lock Screen Passcode Backups"))
                            .font(.subheadline)
                        Text(Bi("管理与恢复 TelephonyUI 原厂按键皮肤", "Manage and restore stock TelephonyUI keypad"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func promptMobileGestaltRestore() {
        Alertinator.shared.alert(
            title: L("确认一键恢复本机原厂参数？"),
            body: MGMsg.revertConfirm,
            actionLabel: L("确认恢复原厂"),
            action: {
                switch mgExecuteFactoryRestore(alsoResetConfigAndKeypad: false) {
                case .restoredSuccessfully(let details):
                    Haptic.shared.play(.soft)
                    refreshCoreVaultStates()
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
                    Alertinator.shared.alert(title: L("还原 MobileGestalt 失败！"), body: reason)
                }
            }
        )
    }
}

private struct SystemBackupActionRow: View {
    var symbol: String = "arrow.uturn.backward"
    var tint: Color = Color.accentColor
    let title: String
    let subtitle: String?
    let busy: Bool
    let onConfirm: () -> Void
    @State private var confirm = false

    var body: some View {
        HStack(spacing: 12) {
            ToolIcon(symbol: symbol, tint: tint, size: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(FL("Restore")) {
                confirm = true
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.15), in: Capsule())
            .foregroundStyle(Color.accentColor)
            .buttonStyle(.plain)
            .disabled(busy)
            .confirmationDialog(title, isPresented: $confirm, titleVisibility: .visible) {
                Button(FL("Restore"), action: onConfirm)
                Button(FL("Cancel"), role: .cancel) {}
            }
        }
        .padding(.vertical, 2)
    }
}

struct BackupRow: View {
    let entry: BackupEntry
    let dateText: String
    let onRestore: () -> Void
    let onDelete: () -> Void
    @State private var confirm = false
    @State private var artwork: UIImage?
    @State private var showingPreview = false

    var body: some View {
        HStack(spacing: 12) {
            Button {
                showingPreview = true
            } label: {
                // No glass surface over the artwork: on iOS 26 glassEffect would
                // blur/tint the thumbnail itself.
                if let data = entry.thumbnailData, let ui = UIImage(data: data) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                } else {
                    Image(systemName: entry.direction == "flash" ? "creditcard" : "arrow.uturn.backward")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 48, height: 30)
                        .facetGlassSurface(cornerRadius: 6)
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(FL("Preview"))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.cardName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text("\(dateText) · " + String(format: FL("%d files"), entry.fileCount))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(FL("Restore")) {
                confirm = true
            }
            .font(.footnote.weight(.medium))
            .facetGlassButton()
            .controlSize(.small)
            .confirmationDialog(FL("Restore this card?"), isPresented: $confirm, titleVisibility: .visible) {
                Button(FL("Restore"), action: onRestore)
                Button(FL("Cancel"), role: .cancel) {}
            } message: {
                Text(FL("Puts the original pre-write artwork files back."))
            }
        }
        .sheet(isPresented: $showingPreview) {
            NavigationStack {
                VStack(spacing: 18) {
                    Text(entry.cardName).font(.headline)
                    Text(entry.createdAt.formatted()).foregroundStyle(.secondary)
                    if let img = artwork ?? entry.thumbnailData.flatMap({ UIImage(data: $0) }) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        Label(FL("Preview unavailable"), systemImage: "photo")
                    }
                }
                .padding()
                .navigationTitle(FL("Preview"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button(FL("Done")) {
                        showingPreview = false
                    }
                }
                .task {
                    guard artwork == nil else { return }
                    let selected = entry
                    let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                        guard let bytes = CardStore.shared.backupArtwork(selected),
                              let image = Skins.image(fromArt: bytes),
                              let data = Skins.thumbnail(fromImage: image, maxDimension: 960) else {
                            return nil
                        }
                        return UIImage(data: data)
                    }.value
                    artwork = loaded
                }
            }
        }
        .swipeActions {
            Button(role: .destructive, action: onDelete) {
                Label(FL("Delete"), systemImage: "trash")
            }
        }
    }
}
