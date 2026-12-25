// SPDX-License-Identifier: GPL-3.0-only
//
//  AgentBridgeView.swift
//  ErosionX
//
//  Minimal Apple-native control panel for the USB (usbmuxd) & LAN Data Bridge.
//

import SwiftUI

struct AgentBridgeView: View {
    @StateObject private var server = AgentBridgeServer.shared
    @State private var copiedToast: String?

    private var isBridgeRunning: Bool {
        if case .running = server.state { return true }
        return false
    }

    var body: some View {
        List {
            channelControlSection
            optionsSection
            requestLogSection
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("联机数据桥", "Data Bridge"))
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
        }
    }

    // MARK: - Section 1: Channel Status, Endpoints & Dynamic PIN

    @ViewBuilder
    private var channelControlSection: some View {
        Section {
            HStack(spacing: 12) {
                ToolIcon(
                    symbol: "cable.connector.horizontal",
                    tint: isBridgeRunning ? (server.allowWriteAccess ? Color.accentColor : .green) : .secondary,
                    size: 38
                )
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(statusHeadline)
                            .font(.subheadline.weight(.semibold))
                        Text(server.allowWriteAccess ? Bi("读写", "R/W") : Bi("只读", "R/O"))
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
                        "USB 端口 \(String(server.boundPort)) · 局域网 \(server.wifiIP ?? "未连接 Wi-Fi")",
                        "USB port \(String(server.boundPort)) · LAN \(server.wifiIP ?? "Offline")"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)

            if isBridgeRunning {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Bi("动态 6 位 PIN", "6-Digit PIN"))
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
                            copiedToast == "PIN" ? Bi("已复制", "Copied") : Bi("复制", "Copy"),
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

                LabeledContent(Bi("USB 端口 (usbmuxd)", "USB Port (usbmuxd)")) {
                    Text(String(server.boundPort))
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                if let url = server.lanURLString {
                    HStack {
                        Text(Bi("局域网地址", "LAN Address"))
                        Spacer()
                        Text(url)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Button {
                            copyWithFeedback(url, label: "URL")
                        } label: {
                            Text(copiedToast == "URL" ? Bi("已复制", "Copied") : Bi("复制", "Copy"))
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                Button(role: .destructive) {
                    server.stop()
                    Haptic.shared.play(.soft)
                } label: {
                    HStack {
                        Spacer()
                        Label(Bi("停止数据桥", "Stop Data Bridge"), systemImage: "stop.circle.fill")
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
                        Label(Bi("启动联机数据桥", "Start Data Bridge"), systemImage: "play.fill")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
            }
        } header: {
            Text(Bi("数据通路", "Data Channel"))
        }
    }

    // MARK: - Section 2: Access & Session Options

    @ViewBuilder
    private var optionsSection: some View {
        Section {
            Toggle(Bi("允许写入与修改", "Allow Write Access"), isOn: $server.allowWriteAccess)

            if server.allowWriteAccess {
                Toggle(Bi("覆盖前自动创建 .erosionx.bak 备份", "Auto-Backup (.erosionx.bak) Before Write"), isOn: $server.autoBackupOnWrite)
            }

            Toggle(Bi("后台常驻保持连接（直至手动停止）", "Stay Connected Permanently in Background"), isOn: $server.keepAliveInBackground)

            Toggle(Bi("切至后台时灵动岛显示动态 PIN", "Show Dynamic PIN on Dynamic Island"), isOn: $server.showPINOnDynamicIsland)
        } header: {
            Text(Bi("通路选项", "Options"))
        }
    }

    // MARK: - Section 3: Compact Request Log

    @ViewBuilder
    private var requestLogSection: some View {
        Section(Bi(
            "请求记录（\(server.totalRequestsServed)）",
            "Request Log (\(server.totalRequestsServed))"
        )) {
            if server.events.isEmpty {
                Text(Bi("暂无请求", "No requests yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(server.events.prefix(25)) { ev in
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
            return Bi("未启动", "Stopped")
        case .starting:
            return Bi("正在启动…", "Starting...")
        case .running(let port):
            return Bi("运行中 · :\(String(port))（连接 \(server.activeConnectionsCount)）", "Running · :\(String(port)) (\(server.activeConnectionsCount) active)")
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
}
