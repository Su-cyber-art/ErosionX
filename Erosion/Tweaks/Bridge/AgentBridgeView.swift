// SPDX-License-Identifier: GPL-3.0-only
//
//  AgentBridgeView.swift
//  ErosionX
//
//  Apple-native control panel for the Mac USB/LAN Read-Write Agent Bridge
//  plus on-device 2-tap A/B Snapshot & Plist Key-Diff capture workbench.
//

import SwiftUI

private enum LocalDiffPreset: String, CaseIterable, Identifiable {
    case preferences
    case springboard
    case selectedApp
    case customPath

    var id: String { rawValue }
    var title: String {
        switch self {
        case .preferences:
            return Bi("系统与全局偏好 (Preferences)", "System Preferences")
        case .springboard:
            return Bi("SpringBoard 桌面与状态栏", "SpringBoard Directory")
        case .selectedApp:
            return Bi("指定第三方应用容器", "Installed App Container")
        case .customPath:
            return Bi("自定义路径表达式", "Custom Path Expression")
        }
    }
}

struct AgentBridgeView: View {
    @StateObject private var server = AgentBridgeServer.shared

    @State private var preset: LocalDiffPreset = .preferences
    @State private var appCandidates: [BridgeContainerEntry] = []
    @State private var selectedAppBundleID: String = ""
    @State private var customPathText: String = "prefs"
    @State private var isCapturingSnap = false
    @State private var isRunningDiff = false
    @State private var activeBaseline: BridgeSnapshotMeta? = AgentBridgeSnapshotStore.shared.latestSnapshot()
    @State private var lastDiffReport: BridgeSnapshotDiffReport?
    @State private var copiedToast: String?

    private var isBridgeRunning: Bool {
        if case .running = server.state { return true }
        return false
    }

    private var effectiveTargetExpr: String {
        switch preset {
        case .preferences:
            return "prefs"
        case .springboard:
            return "springboard"
        case .selectedApp:
            return selectedAppBundleID.isEmpty ? "prefs" : "app:\(selectedAppBundleID)"
        case .customPath:
            let t = customPathText.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "prefs" : t
        }
    }

    var body: some View {
        List {
            bridgeControlSection
            connectionGuideSection
            localSnapshotDiffSection
            if let report = lastDiffReport {
                diffResultSections(report)
            }
            auditLogSection
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("Mac 联机探测与读写桥", "Mac Agent Bridge"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if isBridgeRunning {
                        server.stop()
                    } else {
                        server.start()
                    }
                } label: {
                    Text(isBridgeRunning ? Bi("停止", "Stop") : Bi("启动", "Start"))
                        .fontWeight(.semibold)
                        .foregroundStyle(isBridgeRunning ? .red : Color.accentColor)
                }
            }
        }
        .onAppear {
            server.refreshNetworkAddress()
            activeBaseline = AgentBridgeSnapshotStore.shared.latestSnapshot()
            if appCandidates.isEmpty {
                Task {
                    let apps = await server.collectContainers(kindFilter: "app", query: "", resolveXattr: false)
                        .filter { !$0.identifier.lowercased().hasPrefix("com.apple.") }
                    appCandidates = apps
                    if selectedAppBundleID.isEmpty, let first = apps.first {
                        selectedAppBundleID = first.identifier
                    }
                }
            }
        }
    }

    // MARK: - Section 1: Bridge Status, Dynamic PIN & Read-Write Policy

    @ViewBuilder
    private var bridgeControlSection: some View {
        Section {
            HStack(spacing: 12) {
                ToolIcon(
                    symbol: "cable.connector.horizontal",
                    tint: isBridgeRunning ? (server.allowWriteAccess ? Color.accentColor : .green) : Color.accentColor,
                    size: 38
                )
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(statusHeadline)
                            .font(.subheadline.weight(.semibold))
                        Text(server.allowWriteAccess ? Bi("读写全开", "READ & WRITE") : Bi("仅只读", "READ-ONLY"))
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                (server.allowWriteAccess ? Color.accentColor : Color.green).opacity(0.16),
                                in: Capsule()
                            )
                            .foregroundStyle(server.allowWriteAccess ? Color.accentColor : .green)
                    }
                    Text(Bi(
                        "支持容器浏览、Plist 无损改键并自动刷 cfprefsd、原位写入、去广告锁与 SQLite 读写（内置防白苹果护栏）",
                        "Container R/W, lossless Plist key patching + cfprefsd sync, in-place F_FULLFSYNC writes, ad-lock & SQLite"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)

            if isBridgeRunning {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("动态 6 位授权 PIN 码", "Dynamic 6-Digit Auth PIN"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(server.pin)
                            .font(.system(size: 28, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.accentColor)
                            .kerning(2)
                    }
                    Spacer()
                    Button {
                        copyWithFeedback(server.pin, label: "PIN")
                    } label: {
                        Label(
                            copiedToast == "PIN" ? Bi("已复制", "Copied") : Bi("复制 PIN", "Copy"),
                            systemImage: copiedToast == "PIN" ? "checkmark.circle.fill" : "doc.on.doc"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        server.rotatePIN()
                        Haptic.shared.play(.soft)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel(Bi("刷新 PIN", "Rotate PIN"))
                }
                .padding(.vertical, 4)

                Button(role: .destructive) {
                    server.stop()
                    Haptic.shared.play(.soft)
                } label: {
                    HStack {
                        Spacer()
                        Label(Bi("立即断开联机并释放沙盒句柄", "Stop Bridge & Release Handles"), systemImage: "stop.circle.fill")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
            } else {
                Button {
                    server.start()
                    Haptic.shared.notify(.success)
                } label: {
                    HStack {
                        Spacer()
                        Label(Bi("启动 Mac 联机探测与读写桥", "Start Mac Read-Write Bridge"), systemImage: "play.fill")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
            }

            Toggle(isOn: $server.allowWriteAccess) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Bi("允许联机写入、改键与权限操作", "Allow Remote Writes & Edits"))
                        .font(.subheadline)
                    Text(Bi("开启后可从 Mac 直改 Plist、替换文件、锁广告目录（自动拦截 MobileGestalt 与钥匙串）", "Enables Plist edits, file uploads, chmod/ad-lock & SQLite writes (MobileGestalt & Keychain protected)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if server.allowWriteAccess {
                Toggle(isOn: $server.autoBackupOnWrite) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("首次修改前自动留存 .erosionx.bak", "Auto-Create .erosionx.bak Backup"))
                            .font(.subheadline)
                        Text(Bi("基于 APFS 零空间克隆保留原始文件，随时支持一键回滚还原", "Zero-space APFS clone backup before first edit for instant 1-command rollback"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Toggle(isOn: $server.keepAliveInBackground) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Bi("后台抓包保活（约 3 分钟）", "Background Keep-Alive (~3 min)"))
                        .font(.subheadline)
                    Text(Bi("切去系统「设置」或目标 App 触发改动时保持 USB 连接不断开", "Keeps USB bridge alive while switching to iOS Settings or target apps"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(Bi("联机服务与读写权限", "Bridge Service & Write Policy"))
        }
    }

    // MARK: - Section 2: USB & LAN Connection Details

    @ViewBuilder
    private var connectionGuideSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Bi("USB 有线直连（推荐 · 免配环境）", "USB Direct via macOS usbmuxd (Recommended)"))
                        .font(.subheadline.weight(.medium))
                    Text(Bi(
                        "插上数据线即可直通端口 \(server.boundPort)，无需同一 Wi-Fi，不受路由器隔离影响",
                        "Tunnels directly to port \(server.boundPort) over USB cable via /var/run/usbmuxd"
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if isBridgeRunning {
                    Button {
                        copyWithFeedback(server.macUSBQuickCommand, label: "CMD")
                    } label: {
                        Text(copiedToast == "CMD" ? Bi("已复制", "Copied") : Bi("复制命令", "Copy Cmd"))
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 10) {
                Image(systemName: "wifi")
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Bi("局域网读写工作台 / HTTP 地址", "LAN Web Workbench & API"))
                        .font(.subheadline.weight(.medium))
                    Text(server.lanURLString ?? Bi("启动后显示局域网地址（未连 Wi-Fi 时仍可走 USB）", "Start bridge to view LAN URL (USB works even without Wi-Fi)"))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let url = server.lanURLString {
                    Button {
                        copyWithFeedback(url, label: "URL")
                    } label: {
                        Text(copiedToast == "URL" ? Bi("已复制", "Copied") : Bi("复制", "Copy"))
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        } header: {
            Text(Bi("连接通道（USB / 局域网双模）", "Transport Channels (USB & LAN)"))
        } footer: {
            Text(Bi(
                "连接数据线后把 6 位 PIN 发给 Mac 端助手（或使用 scripts/erosionx-bridge.py），即可秒查 CSStore2 全机容器、前后快照抓包对比、直改 Plist 隐藏开关并同步 cfprefsd、上传替换文件或一键锁死新发现的开屏广告目录。",
                "Share the 6-digit PIN with your Mac assistant (or run scripts/erosionx-bridge.py) to explore CSStore2 containers, diff A/B snapshots, patch Plist keys with cfprefsd sync, replace files in-place, or lock newly discovered ad folders."
            ))
        }
    }

    // MARK: - Section 3: On-Device 2-Tap Snapshot A/B Diff Workbench

    @ViewBuilder
    private var localSnapshotDiffSection: some View {
        Section {
            Picker(Bi("抓包目标", "Target Scope"), selection: $preset) {
                ForEach(LocalDiffPreset.allCases) { p in
                    Text(p.title).tag(p)
                }
            }

            if preset == .selectedApp {
                if appCandidates.isEmpty {
                    Text(Bi("未加载到第三方应用列表，请改用自定义路径", "No third-party app list available; use custom path"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(Bi("选择应用", "Target App"), selection: $selectedAppBundleID) {
                        ForEach(appCandidates) { app in
                            Text("\(app.displayName) (\(app.identifier))")
                                .tag(app.identifier)
                        }
                    }
                }
            } else if preset == .customPath {
                HStack {
                    Text(Bi("路径", "Path"))
                    Spacer()
                    TextField("prefs | app:com.tencent.xin | /var/mobile/...", text: $customPathText)
                        .font(.system(.footnote, design: .monospaced))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            if let base = activeBaseline {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("已就绪基准快照 [\(base.label)]", "Baseline Snapshot [\(base.label)] Ready"))
                            .font(.caption.weight(.semibold))
                        Text("\(base.rootPath) · \(base.entryCount) 项 · \(base.parsedPlistCount) 个 Plist")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        AgentBridgeSnapshotStore.shared.clearAll()
                        activeBaseline = nil
                        lastDiffReport = nil
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
            }

            HStack(spacing: 10) {
                Button {
                    captureLocalBaseline()
                } label: {
                    HStack(spacing: 5) {
                        if isCapturingSnap { ProgressView().controlSize(.small) }
                        Label(Bi("1. 拍基准快照 A", "1. Capture Baseline A"), systemImage: "camera.metering.spot")
                            .font(.footnote.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(isCapturingSnap || isRunningDiff)

                Button {
                    runLocalDiff()
                } label: {
                    HStack(spacing: 5) {
                        if isRunningDiff { ProgressView().controlSize(.small) }
                        Label(Bi("2. 对比抓包变化", "2. Diff Changes"), systemImage: "arrow.left.arrow.right")
                            .font(.footnote.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)
                .disabled(activeBaseline == nil || isCapturingSnap || isRunningDiff)
            }
            .padding(.vertical, 2)
        } header: {
            Text(Bi("本机前后快照 Diff 抓包（挖隐藏开关 / 去广告目录）", "On-Device Snapshot Diff (Hunt Tweaks & Ad Folders)"))
        } footer: {
            Text(Bi(
                "用法：先点「1. 拍基准快照 A」，切去系统设置拨动某个开关（或打开某 App 触发一次开屏广告），再回来点「2. 对比抓包变化」，即可精确抓出刚变化的 .plist 键名或新建缓存目录。",
                "Capture Baseline A, toggle a setting in iOS or trigger an app splash ad, then tap Diff Changes to pinpoint mutated .plist keys and newly created folders."
            ))
        }
    }

    @ViewBuilder
    private func diffResultSections(_ report: BridgeSnapshotDiffReport) -> some View {
        Section(Bi(
            "抓包对比结果（键值 \(report.plistKeyDiffCount) · 新增 \(report.addedCount) · 修改 \(report.modifiedCount)）",
            "Diff Summary (Keys \(report.plistKeyDiffCount) · +\(report.addedCount) · ~\(report.modifiedCount))"
        )) {
            if report.plistDiffs.isEmpty && report.addedFiles.isEmpty && report.modifiedFiles.isEmpty && report.removedFiles.isEmpty {
                Text(Bi("未检测到任何文件或 Plist 键值变化", "No file or Plist key mutations detected yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(report.plistDiffs.prefix(60)) { kd in
                Button {
                    let text = "\(kd.relativeFile) -> \(kd.keyPath): \(kd.oldValue) => \(kd.newValue)"
                    UIPasteboard.general.string = text
                    Haptic.shared.play(.soft)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(kd.relativeFile)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .lineLimit(1)
                            Spacer()
                            Text(kd.changeKind.uppercased())
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Text(kd.keyPath)
                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(kd.oldValue)  →  \(kd.newValue)")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }

            ForEach((report.addedFiles + report.modifiedFiles).prefix(40)) { fd in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(fd.changeKind == "added" ? Bi("新增", "ADDED") : Bi("修改", "MODIFIED"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(fd.changeKind == "added" ? .green : .orange)
                        Text(fd.relativePath)
                            .font(.system(.caption, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if let sz = fd.newSize, fd.itemKind == "file" {
                            Text(AppContainerDirectoryHelper.formatBytes(sz))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }

    // MARK: - Section 4: Live Request Audit Log

    @ViewBuilder
    private var auditLogSection: some View {
        Section(Bi(
            "联机读写审计流水（累计 \(server.totalRequestsServed) 次）",
            "Live Request Audit Log (\(server.totalRequestsServed) served)"
        )) {
            if server.events.isEmpty {
                Text(Bi("暂无联机请求记录", "No bridge requests yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(server.events.prefix(30)) { ev in
                    HStack(alignment: .top, spacing: 8) {
                        Text(ev.method)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((ev.isError ? Color.red : Color.accentColor).opacity(0.15), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .foregroundStyle(ev.isError ? .red : Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ev.message)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(ev.isError ? .red : .primary)
                            Text(Self.timeFormatter.string(from: ev.timestamp))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    // MARK: - Helpers

    private var statusHeadline: String {
        switch server.state {
        case .stopped:
            return Bi("联机桥未启动", "Bridge Stopped")
        case .starting:
            return Bi("正在启动监听…", "Starting Listener...")
        case .running(let port):
            return Bi("运行中 · 端口 \(port)（连接 \(server.activeConnectionsCount)）", "Listening on :\(port) (\(server.activeConnectionsCount) active)")
        case .failed(let msg):
            return Bi("启动失败：\(msg)", "Failed: \(msg)")
        }
    }

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    private func copyWithFeedback(_ value: String, label: String) {
        UIPasteboard.general.string = value
        Haptic.shared.play(.soft)
        copiedToast = label
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if copiedToast == label {
                copiedToast = nil
            }
        }
    }

    private func captureLocalBaseline() {
        let expr = effectiveTargetExpr
        isCapturingSnap = true
        lastDiffReport = nil
        switch server.resolvePathAndEnsureAccess(expr, requireWrite: false) {
        case .failure(let err):
            isCapturingSnap = false
            Alertinator.shared.alert(
                title: Bi("无法读取目标路径", "Target Inaccessible"),
                body: err.localizedDescription
            )
        case .success(let canonical):
            if canonical.hasPrefix("/private/var/mobile/Library/Preferences") {
                AgentBridgeMutator.flushAllCFPreferences()
            }
            Task.detached(priority: .userInitiated) {
                let res = Result {
                    try AgentBridgeSnapshotStore.shared.captureSnapshot(
                        rootPath: canonical,
                        label: "A",
                        maxDepth: 5,
                        includePlists: true
                    )
                }
                await MainActor.run {
                    isCapturingSnap = false
                    switch res {
                    case .success(let meta):
                        activeBaseline = meta
                        Haptic.shared.notify(.success)
                    case .failure(let err):
                        Alertinator.shared.alert(
                            title: Bi("创建基准快照失败", "Snapshot Failed"),
                            body: err.localizedDescription
                        )
                    }
                }
            }
        }
    }

    private func runLocalDiff() {
        guard let base = activeBaseline else { return }
        isRunningDiff = true
        _ = server.resolvePathAndEnsureAccess(base.rootPath, requireWrite: false)
        Task.detached(priority: .userInitiated) {
            let res = Result {
                try AgentBridgeSnapshotStore.shared.diffAgainstLive(baseID: base.id, includePlists: true)
            }
            await MainActor.run {
                isRunningDiff = false
                switch res {
                case .success(let rep):
                    lastDiffReport = rep
                    Haptic.shared.notify(.success)
                case .failure(let err):
                    Alertinator.shared.alert(
                        title: Bi("对比抓包失败", "Diff Failed"),
                        body: err.localizedDescription
                    )
                }
            }
        }
    }
}
