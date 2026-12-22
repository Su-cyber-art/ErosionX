// SPDX-License-Identifier: GPL-3.0-only
//
//  SandboxTokenView.swift
//  ErosionX
//
//  Unified Exploit Route switcher (Auto / splork / worse_query) & Sandbox Token (blobswap) manager.

import SwiftUI
import UIKit

struct SandboxTokenView: View {
    @ObservedObject private var langMgr = LocalizationManager.shared
    @AppStorage("ErosionX.access.route.v1") private var selectedRouteRaw: Int = Int(GXAccessRoute.auto.rawValue)
    @State private var paths: [String] = GXSandboxToken.activeTokenPaths()
    @State private var helperToken: String = GXSandboxToken.lastHelperToken
    @State private var isActivating = false

    private var currentRoute: GXAccessRoute {
        GXAccessRoute(rawValue: selectedRouteRaw) ?? .auto
    }

    private var routeBinding: Binding<Int> {
        Binding(
            get: { Int(currentRoute.rawValue) },
            set: { newValue in
                let route = GXAccessRoute(rawValue: newValue) ?? .auto
                let normalized = Int(route.rawValue)
                if selectedRouteRaw != normalized {
                    selectedRouteRaw = normalized
                }
                wq.setAccessRoute(route)
            }
        )
    }

    private var activeGroups: [String] {
        GXEntitlementsReader.usableAppGroups()
    }

    var body: some View {
        List {
            Section {
                Picker(Bi("沙盒访问路由", "Exploit Access Route"), selection: routeBinding) {
                    Text("Auto").tag(0)
                    Text("splork").tag(1)
                    Text("worse_query").tag(2)
                }
                .pickerStyle(.segmented)

                LabeledContent(
                    Bi("当前激活策略", "Active Strategy"),
                    value: wq.effectiveRouteSummary(for: currentRoute, hasTokenCoverage: !paths.isEmpty)
                )
                LabeledContent(
                    Bi("可用安全 App Group", "Usable Safe App Groups"),
                    value: activeGroups.isEmpty ? Bi("未检测到", "None") : "\(activeGroups.count)"
                )
                if GXEntitlementsReader.isRunningInLiveContainer() {
                    LabeledContent(
                        "LiveContainer",
                        value: GXMGTokenAccess.hasSafeAppGroupForCurrentOS()
                            ? Bi("已保护宿主证书（安全可用）", "Host Protected (Ready)")
                            : Bi("需额外空 App Group 或导入 Token", "Needs Extra Group or Token")
                    )
                }
            } header: {
                HeaderLabel(Bi("漏洞路由引擎 (iOS 26.0 – 27.4 Beta)", "Exploit Route Engine (iOS 26.0 – 27.4 Beta)"), symbol: "point.3.connected.trianglepath.dotted")
            } footer: {
                Text(Bi(
                    "Auto 会在 iOS 27.3+（worse_query 已修补）及非容器目录自动切换至 splork 路由，在 iOS 26.0–27.2 自动启用多标志位兼容与回退保护，同时严禁触碰 LiveContainer 活动证书容器。",
                    "Auto automatically selects splork on iOS 27.3+ and non-container paths, uses multi-flag fallback on iOS 26.0–27.2, and protects LiveContainer's active certificate App Group."
                ))
            }

            Section {
                Button {
                    activateAndCopy()
                } label: {
                    HStack(spacing: 8) {
                        if isActivating {
                            ProgressView()
                        } else {
                            Image(systemName: helperToken.isEmpty ? "bolt.horizontal.circle" : "checkmark.circle.fill")
                                .foregroundStyle(helperToken.isEmpty ? Color.accentColor : Color.green)
                        }
                        Text(isActivating
                             ? Bi("正在签发沙盒令牌…", "Issuing Sandbox Token…")
                             : Bi("激活并复制沙盒令牌 (Activation Helper)", "Activate & Copy Sandbox Token"))
                        Spacer(minLength: 0)
                    }
                }
                .disabled(isActivating)

                if !helperToken.isEmpty {
                    HStack {
                        Text(helperToken)
                            .font(.system(.footnote, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer(minLength: 8)
                        Button {
                            UIPasteboard.general.string = helperToken
                            Haptic.shared.play(.soft)
                            Alertinator.shared.alert(
                                title: Bi("已复制令牌", "Token Copied"),
                                body: Bi("沙盒扩展令牌已复制到剪贴板，可粘贴至其他 Bundle ID 或单 App Group 的 LiveContainer 实例中。", "Sandbox extension token copied to clipboard.")
                            )
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                    }

                    Button(role: .destructive) {
                        GXSandboxToken.lastHelperToken = ""
                        helperToken = ""
                    } label: {
                        Label(Bi("清除已生成的辅助令牌", "Clear Helper Token"), systemImage: "trash")
                    }
                }
            } header: {
                HeaderLabel(Bi("跨 Bundle ID 令牌签发器", "Cross-Bundle Activation Helper"), symbol: "key.horizontal")
            } footer: {
                Text(Bi(
                    "通过当前漏洞路由签发可跨进程传递的读写沙盒令牌（含应用数据容器、AppGroup、Media、Library 与 MobileGestalt 缓存目录）。",
                    "Grants and issues transferable read-write sandbox extension tokens for other Bundle IDs or single-group LiveContainer installs."
                ))
            }

            Section {
                Button {
                    pasteFromClipboard()
                } label: {
                    Label(Bi("从剪贴板导入外部沙盒令牌", "Paste Token from Clipboard"), systemImage: "doc.on.clipboard")
                }

                if !paths.isEmpty {
                    Button(role: .destructive) {
                        GXSandboxToken.clearImportedTokens()
                        paths = GXSandboxToken.activeTokenPaths()
                    } label: {
                        Label(Bi("清除已导入的外部令牌", "Clear Imported Tokens"), systemImage: "trash")
                    }
                }
            } header: {
                HeaderLabel(Bi("导入外部令牌 (blobswap)", "Import External Token (blobswap)"), symbol: "arrow.down.doc")
            } footer: {
                Text(Bi(
                    "粘贴由 blobswap 或独立激活助手生成的令牌后，ErosionX 无需特定描述文件 App ID 或额外 App Group 即可直接获得沙盒读写权限，并在下次启动时自动重放。",
                    "Paste a sandbox token from blobswap or another helper build so ErosionX can access device paths without needing extra App Groups."
                ))
            }

            if !paths.isEmpty {
                Section {
                    ForEach(paths, id: \.self) { path in
                        Text(path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    HeaderLabel(Bi("当前已覆盖的令牌路径 (\(paths.count))", "Active Covered Paths (\(paths.count))"), symbol: "checkmark.shield")
                }
            }
        }
        .navigationTitle(Bi("漏洞路由与沙盒令牌", "Exploit Route & Tokens"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            selectedRouteRaw = Int(GXAccessRouteSelected().rawValue)
            paths = GXSandboxToken.activeTokenPaths()
            helperToken = GXSandboxToken.lastHelperToken
        }
    }

    private func activateAndCopy() {
        guard !isActivating else { return }
        isActivating = true
        Task {
            let result: [String: Any] = await Task.detached(priority: .userInitiated) {
                GXSandboxToken.activateHelper()
            }.value
            let combined = result["combined"] as? String ?? ""
            let errors = result["errors"] as? [String] ?? []
            isActivating = false
            if !combined.isEmpty {
                helperToken = combined
                UIPasteboard.general.string = combined
                paths = GXSandboxToken.activeTokenPaths()
                Haptic.shared.play(.soft)
                let msg = errors.isEmpty
                    ? Bi("沙盒令牌已成功激活并复制到剪贴板。", "Activation succeeded. Token copied to clipboard.")
                    : Bi("已复制可用令牌，部分路径未签发：\n", "Token copied, but some paths failed:\n") + errors.joined(separator: "\n")
                Alertinator.shared.alert(title: Bi("激活成功", "Activated"), body: msg)
            } else {
                helperToken = GXSandboxToken.lastHelperToken
                let detail = errors.isEmpty ? "" : "\n" + errors.joined(separator: "\n")
                Alertinator.shared.alert(
                    title: Bi("激活失败", "Activation Failed"),
                    body: Bi("无法签发沙盒令牌，请确认签名包含有效 App Group 或 Siri 权限。", "Could not issue sandbox tokens.") + detail
                )
            }
        }
    }

    private func pasteFromClipboard() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            Alertinator.shared.alert(
                title: Bi("剪贴板为空", "Clipboard Empty"),
                body: Bi("请先从 blobswap 或激活助手复制沙盒扩展令牌。", "Copy a sandbox token to the clipboard first.")
            )
            return
        }
        let result = GXSandboxToken.importTokens(raw)
        paths = GXSandboxToken.activeTokenPaths()
        let consumed = (result["consumed"] as? NSNumber)?.intValue ?? 0
        if consumed > 0 {
            Haptic.shared.play(.soft)
            Alertinator.shared.alert(
                title: Bi("令牌导入成功", "Token Imported"),
                body: Bi("已成功消费并持久化 \(consumed) 条沙盒扩展令牌。", "Imported and activated \(consumed) sandbox token(s).")
            )
        } else {
            Alertinator.shared.alert(
                title: Bi("令牌无效或已过期", "Invalid or Expired Token"),
                body: Bi("内核拒绝消费剪贴板中的沙盒令牌，请重新生成后重试。", "The kernel rejected the token from clipboard.")
            )
        }
    }
}
