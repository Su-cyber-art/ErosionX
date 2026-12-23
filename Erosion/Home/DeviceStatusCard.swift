// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

struct DeviceStatusCard: View {
    let searching: Bool
    @EnvironmentObject private var mgr: ErosionManager
    @ObservedObject private var vault = APFSStagingVault.shared
    @AppStorage("ErosionX.access.route.v1") private var selectedRouteRaw = Int(GXAccessRoute.auto.rawValue)

    private var hasRouteWarning: Bool {
        isWorseQueryPatchedOS() && GXAccessRoute(rawValue: selectedRouteRaw) == .worseQuery
    }

    private var hasContainerWarning: Bool {
        isRunningInLiveContainer()
            && !GXMGTokenAccess.hasSafeAppGroupForCurrentOS()
            && GXSandboxToken.activeTokenPaths().isEmpty
    }

    var body: some View {
        let pending = vault.activeStagedItemsCount
        if pending > 0 {
            Section {
                NavigationLink(value: TweakItemID.appDataBackup) {
                    warning(
                        symbol: "externaldrive.badge.exclamationmark",
                        title: Bi("有 \(pending) 份存档待还原", "Pending restores: \(pending)"),
                        detail: Bi("还原前请勿卸载 ErosionX。点此管理存档。", "Do not uninstall ErosionX before restoring. Tap to manage saves.")
                    )
                }
            }
        }

        if hasRouteWarning || hasContainerWarning {
            Section {
                NavigationLink(value: TweakItemID.sandboxTokens) {
                    if hasRouteWarning {
                        warning(
                            symbol: "exclamationmark.triangle.fill",
                            title: Bi("当前路由不可用", "Route unavailable"),
                            detail: Bi("此系统版本已修补 worse_query，请检查路由设置。", "This OS version has patched worse_query. Review route settings.")
                        )
                    } else {
                        warning(
                            symbol: "shippingbox.fill",
                            title: Bi("LiveContainer 宿主证书受保护", "LiveContainer host protected"),
                            detail: Bi("当前缺少可用的 App Group 或令牌，请检查配置。", "No available App Group or token. Review your configuration.")
                        )
                    }
                }
            }
        } else if !searching {
            Section {
                Button { mgr.showConsole = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isPad() ? "ipad" : "iphone")
                            .font(.system(size: 25, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 44, height: 44)
                            .background(Color.accentColor.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                deviceInfo.fixedSize()
                                Spacer(minLength: 8)
                                status.fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                deviceInfo
                                status
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Bi("查看运行环境与日志", "View environment and logs"))
            }
        }
    }

    private var deviceInfo: some View {
        let model = machineName()
        return VStack(alignment: .leading, spacing: 3) {
            Text(BatteryCalibrationEngine.specsByProductType[model]?.marketingName ?? model)
                .font(.headline)
            Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var status: some View {
        if vault.activeStagedItemsCount > 0 {
            Text(Bi("运行环境", "Environment"))
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Label {
                Text(Bi("暂无提醒", "No alerts"))
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .font(.caption.weight(.medium))
        }
    }

    private func warning(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
