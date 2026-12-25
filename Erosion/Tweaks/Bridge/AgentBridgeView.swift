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
    @State private var showPromptPreview = false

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
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showPromptPreview = true
                } label: {
                    Image(systemName: "doc.text.magnifyingglass")
                }
                .accessibilityLabel(Bi("预览 AI 提示词", "Preview AI Prompt"))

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
        .sheet(isPresented: $showPromptPreview) {
            AgentBridgePromptPreviewSheet(server: server)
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

    // MARK: - Section 2: Zero-Script AI Agent Prompt & LAN Web Workbench

    @ViewBuilder
    private var connectionGuideSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Bi("发给 AI Agent 的免脚本联机提示词", "Zero-Script AI Agent Connection Prompt"))
                            .font(.subheadline.weight(.semibold))
                        Text(Bi(
                            "无需下载任何脚本！内置当前 6 位 PIN、macOS 原生 USB (usbmuxd) 20 行直连代码与全套读写/抓包 API 手册，直接粘贴给 Claude Code / Cursor / Antigravity / Codex 即可操控。",
                            "No external script needed! Embeds live 6-digit PIN, 20-line macOS native USB (usbmuxd) Python snippet, and full Read/Diff/Write API manual for Claude Code / Cursor / Antigravity / Codex."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        startIfNeededAndCopyAgentPrompt()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: copiedToast == "PROMPT" ? "checkmark.circle.fill" : "doc.on.clipboard.fill")
                            Text(
                                copiedToast == "PROMPT"
                                    ? Bi("已复制 AI 联机提示词", "AI Prompt Copied!")
                                    : (isBridgeRunning
                                        ? Bi("一键复制 AI 联机提示词", "Copy AI Agent Prompt")
                                        : Bi("启动并复制 AI 联机提示词", "Start & Copy AI Prompt"))
                            )
                            .font(.footnote.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentColor)

                    Button {
                        if !isBridgeRunning {
                            server.start()
                        }
                        showPromptPreview = true
                    } label: {
                        Text(Bi("预览", "Preview"))
                            .font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 3)

            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Bi("USB 数据线直通端口 \(server.boundPort)", "USB Direct via macOS usbmuxd :\(server.boundPort)"))
                        .font(.subheadline.weight(.medium))
                    Text(Bi(
                        "插线即通（解锁手机并信任此电脑），无视校园网/公司路由器 Wi-Fi 隔离",
                        "Works over USB cable without Wi-Fi; immune to AP/router client isolation"
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Image(systemName: "wifi")
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Bi("局域网浏览器读写台（免脚本直开）", "LAN Browser Workbench (No Script)"))
                        .font(.subheadline.weight(.medium))
                    Text(server.lanURLString.map { "\($0) · " + Bi("用户名留空，密码填 6 位 PIN", "Blank user, password = PIN") }
                         ?? Bi("启动后显示局域网网址（未连 Wi-Fi 时走 USB 即可）", "Start bridge to view LAN URL (USB works without Wi-Fi)"))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let url = server.lanURLString {
                    Button {
                        copyWithFeedback(url, label: "URL")
                    } label: {
                        Text(copiedToast == "URL" ? Bi("已复制", "Copied") : Bi("复制网址", "Copy URL"))
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        } header: {
            Text(Bi("一键接入 Mac AI 助手或浏览器", "One-Tap AI Agent & Browser Access"))
        } footer: {
            Text(Bi(
                "提示：开启苹果「通用剪贴板（接力 Handoff）」时，在手机上点「一键复制 AI 联机提示词」，直接在 Mac 的 AI 对话框按 ⌘V 粘贴并说出你的需求即可；若更换了 PIN 或切换了读写开关，重新点一次复制即可同步最新状态。",
                "Tip: With Apple Universal Clipboard (Handoff), tap Copy AI Agent Prompt on iPhone and press ⌘V directly inside your Mac AI assistant chat. Re-copy anytime after rotating PIN or toggling write mode."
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if copiedToast == label {
                copiedToast = nil
            }
        }
    }

    private func startIfNeededAndCopyAgentPrompt() {
        if !isBridgeRunning {
            server.start()
        }
        copyWithFeedback(server.buildAgentPrompt(), label: "PROMPT")
        Haptic.shared.notify(.success)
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

private struct AgentBridgePromptPreviewSheet: View {
    @ObservedObject var server: AgentBridgeServer
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        let promptText = server.buildAgentPrompt()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(Bi(
                        "将下方完整提示词发送给 Mac 上的任意 AI 编程助手（Antigravity / Claude Code / Cursor / Codex 等），AI 即可免装任何脚本直接通过 USB 数据线或局域网读写、抓包对比。",
                        "Paste this self-contained prompt into any Mac AI coding agent (Antigravity, Claude Code, Cursor, Codex, etc.) to grant zero-script USB/LAN read, diff, and write access."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Text(promptText)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(Bi("AI Agent 联机提示词", "AI Agent Prompt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(Bi("关闭", "Close")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        UIPasteboard.general.string = promptText
                        Haptic.shared.notify(.success)
                        copied = true
                    } label: {
                        Label(
                            copied ? Bi("已复制", "Copied") : Bi("复制全部", "Copy All"),
                            systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc"
                        )
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }
}
