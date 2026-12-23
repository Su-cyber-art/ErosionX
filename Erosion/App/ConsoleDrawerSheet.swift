// SPDX-License-Identifier: GPL-3.0-only
//
//  ConsoleDrawerSheet.swift
//  ErosionX
//
//  Native half-screen / full-screen Console & Environment Drawer (.medium / .large detents),
//  unifying main stdout terminal logs, Facet session logs, active route status, and quick Respring.
//

import SwiftUI
import UIKit

struct ConsoleDrawerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var mgr = ErosionManager.shared
    @ObservedObject private var facetLog = FacetLog.shared
    @ObservedObject private var langMgr = LocalizationManager.shared
    @AppStorage("ErosionX.access.route.v1") private var selectedRouteRaw: Int = Int(GXAccessRoute.auto.rawValue)

    private enum LogChannel: Int, CaseIterable, Identifiable {
        case core = 0
        case tweaks = 1
        var id: Int { rawValue }
    }

    @State private var channel: LogChannel = .core
    @State private var errorsOnly = false

    private static let diagnosticKeywords: [String] = [
        "error", "fail", "warn", "denied", "fatal", "panic",
        "❌", "⚠️", "[!]", "[err]",
        "失败", "错误", "拒绝", "异常", "警告", "拦截"
    ]

    private var currentRoute: GXAccessRoute {
        GXAccessRoute(rawValue: selectedRouteRaw) ?? .auto
    }

    private var activeLogText: String {
        switch channel {
        case .core:
            return mgr.logOutput
        case .tweaks:
            return facetLog.text
        }
    }

    private var issueLines: [String] {
        guard !isActiveLogEmpty else { return [] }
        return activeLogText
            .components(separatedBy: .newlines)
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { return false }
                let lower = trimmed.lowercased()
                return Self.diagnosticKeywords.contains { lower.contains($0) }
            }
    }

    private var displayedLogText: String {
        errorsOnly ? issueLines.joined(separator: "\n") : activeLogText
    }

    private var isActiveLogEmpty: Bool {
        activeLogText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Compact Environment & Quick Action Header Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ToolIcon(symbol: "bolt.shield.fill", tint: Color.accentColor)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(wq.effectiveRouteSummary(
                                for: currentRoute,
                                hasTokenCoverage: !GXSandboxToken.activeTokenPaths().isEmpty
                            ))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)

                            Text("v\(AppInfo.appVersion) (\(AppInfo.appBuild)) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) (\(buildNumber())) · \(machineName())")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 6)

                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                mgr.shouldRespring = true
                            }
                        } label: {
                            Label(Bi("注销", "Respring"), systemImage: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(
                    Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .padding(.horizontal, 16)

                HStack(spacing: 8) {
                    Picker(Bi("日志通道", "Log Channel"), selection: $channel) {
                        Text(Bi("核心运行日志", "Core Terminal")).tag(LogChannel.core)
                        Text(Bi("美化与偏好流水", "Tweaks Session")).tag(LogChannel.tweaks)
                    }
                    .pickerStyle(.segmented)

                    Button {
                        Haptic.shared.play(.soft)
                        errorsOnly.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: errorsOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                            Text(issueLines.isEmpty ? Bi("仅异常", "Issues") : Bi("异常 \(issueLines.count)", "Issues \(issueLines.count)"))
                                .lineLimit(1)
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            errorsOnly ? Color.orange.opacity(0.2) : Color(.secondarySystemGroupedBackground),
                            in: Capsule()
                        )
                        .foregroundStyle(errorsOnly ? Color.orange : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                // Monospaced Native Console Platter
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if isActiveLogEmpty {
                                Text(Bi("暂无日志输出。", "No log output yet."))
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                            } else if errorsOnly && issueLines.isEmpty {
                                Label(
                                    Bi("当前日志无警告或错误记录。", "No warnings or errors in current log."),
                                    systemImage: "checkmark.circle.fill"
                                )
                                .font(.caption)
                                .foregroundStyle(.green)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                            } else {
                                Text(displayedLogText)
                                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("consoleBottom")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .onAppear {
                        proxy.scrollTo("consoleBottom", anchor: .bottom)
                    }
                    .onChange(of: activeLogText.count) { _, _ in
                        proxy.scrollTo("consoleBottom", anchor: .bottom)
                    }
                }
            }
            .padding(.top, 6)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(Bi("运行终端", "Console"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            UIPasteboard.general.string = activeLogText
                            Haptic.shared.play(.soft)
                        } label: {
                            Label(Bi("复制当前日志", "Copy Logs"), systemImage: "doc.on.doc")
                        }
                        .disabled(isActiveLogEmpty)

                        Button {
                            exportActiveLogs()
                        } label: {
                            Label(Bi("导出日志文件", "Share Log File"), systemImage: "square.and.arrow.up")
                        }
                        .disabled(isActiveLogEmpty)

                        Divider()

                        Button(role: .destructive) {
                            switch channel {
                            case .core:
                                mgr.logOutput = ""
                            case .tweaks:
                                facetLog.clear()
                            }
                            Haptic.shared.play(.soft)
                        } label: {
                            Label(Bi("清空当前日志", "Clear Logs"), systemImage: "trash")
                        }
                        .disabled(isActiveLogEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("关闭", symbol: "xmark")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func exportActiveLogs() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let tempURL = URL.temporaryDirectory.appendingPathComponent("ErosionX-Console-\(stamp).log")
        if let data = activeLogText.data(using: .utf8) {
            try? data.write(to: tempURL)
            presentShareSheet(with: tempURL)
        }
    }
}
