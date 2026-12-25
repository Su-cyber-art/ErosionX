// SPDX-License-Identifier: GPL-3.0-only
//
//  DataBridgeLiveActivity.swift
//  ErosionBridgeWidget
//
//  Dynamic Island & Lock Screen Live Activity presenting the live 6-digit Data Bridge PIN.
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private let bridgeAccent = Color(red: 0xCF / 255.0, green: 0x7D / 255.0, blue: 0x46 / 255.0)
private let bridgeBrightAccent = Color(red: 0xF2 / 255.0, green: 0x9E / 255.0, blue: 0x64 / 255.0)

@main
struct ErosionBridgeWidgetBundle: WidgetBundle {
    var body: some Widget {
        DataBridgeLiveActivityWidget()
    }
}

struct DataBridgeLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DataBridgeActivityAttributes.self) { context in
            DataBridgeLockScreenBanner(state: context.state)
                .widgetURL(URL(string: "erosionx://databridge"))
                .activityBackgroundTint(Color.black.opacity(0.82))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let st = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "cable.connector.horizontal")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(bridgeBrightAccent)
                        Text(st.isEnglish ? "Data Bridge" : "联机数据桥")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 5) {
                        Text(st.allowWrite ? (st.isEnglish ? "R/W" : "读写") : (st.isEnglish ? "R/O" : "只读"))
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                (st.allowWrite ? bridgeAccent : Color.green).opacity(0.28),
                                in: Capsule()
                            )
                            .foregroundStyle(st.allowWrite ? bridgeBrightAccent : .green)
                        Text(":\(String(st.port))")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(st.isEnglish ? "DYNAMIC PIN" : "动态 6 位 PIN")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                            Text(st.pin)
                                .font(.system(size: 26, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .kerning(1.8)
                                .foregroundStyle(bridgeBrightAccent)
                            Text(endpointSubtitle(for: st))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 6)

                        HStack(spacing: 8) {
                            Button(intent: RotateDataBridgePINIntent()) {
                                Label(
                                    st.isEnglish ? "PIN" : "换码",
                                    systemImage: "arrow.clockwise"
                                )
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.14), in: Capsule())
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)

                            Button(intent: StopDataBridgeIntent()) {
                                Label(
                                    st.isEnglish ? "Stop" : "停止",
                                    systemImage: "stop.fill"
                                )
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.red.opacity(0.24), in: Capsule())
                                .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.45))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Image(systemName: "cable.connector.horizontal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(bridgeBrightAccent)
                }
                .padding(.leading, 2)
            } compactTrailing: {
                Text(st.pin)
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(bridgeBrightAccent)
                    .padding(.trailing, 2)
            } minimal: {
                Image(systemName: "cable.connector.horizontal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(bridgeBrightAccent)
            }
            .widgetURL(URL(string: "erosionx://databridge"))
            .keylineTint(bridgeAccent)
        }
    }

    private func endpointSubtitle(for st: DataBridgeActivityAttributes.ContentState) -> String {
        if let ip = st.lanIP, !ip.isEmpty {
            return "\(ip):\(String(st.port)) · USB :\(String(st.port))"
        }
        return "USB usbmuxd :\(String(st.port))"
    }
}

private struct DataBridgeLockScreenBanner: View {
    let state: DataBridgeActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "cable.connector.horizontal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(bridgeBrightAccent)
                    Text(state.isEnglish ? "ErosionX Data Bridge" : "ErosionX 联机数据桥")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(state.allowWrite ? (state.isEnglish ? "R/W" : "读写") : (state.isEnglish ? "R/O" : "只读"))
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            (state.allowWrite ? bridgeAccent : Color.green).opacity(0.28),
                            in: Capsule()
                        )
                        .foregroundStyle(state.allowWrite ? bridgeBrightAccent : .green)
                }

                Text(state.pin)
                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .kerning(2)
                    .foregroundStyle(bridgeBrightAccent)

                Text(
                    state.lanIP.map { "http://\($0):\(String(state.port)) · USB :\(String(state.port))" }
                        ?? "USB usbmuxd :\(String(state.port))"
                )
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.65))
            }

            Spacer(minLength: 8)

            VStack(spacing: 8) {
                Button(intent: RotateDataBridgePINIntent()) {
                    Label(state.isEnglish ? "Rotate" : "刷新 PIN", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 86)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button(intent: StopDataBridgeIntent()) {
                    Label(state.isEnglish ? "Stop" : "停止", systemImage: "stop.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 86)
                        .padding(.vertical, 6)
                        .background(Color.red.opacity(0.26), in: Capsule())
                        .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}
